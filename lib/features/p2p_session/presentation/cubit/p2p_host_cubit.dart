import 'dart:async';

import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/history/domain/usecases/save_bill_use_case.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:amitas/features/p2p_session/domain/usecases/generate_guest_invite_link_use_case.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// BLoC Cubit orchestrating the live Mode 2 P2P Host session, automatic local
/// persistence on backgrounding, and fast ICE restart on
/// `AppLifecycleState.resumed`.
final class P2pHostCubit extends Cubit<P2pHostState> {
  /// Creates a [P2pHostCubit].
  P2pHostCubit({
    required P2pHostSessionRepository sessionRepository,
    required GenerateGuestInviteLinkUseCase generateInviteLink,
    required SaveBillUseCase saveBill,
    String initialBaseUrl = GenerateGuestInviteLinkUseCase.defaultBaseUrl,
  })  : _sessionRepository = sessionRepository,
        _generateInviteLink = generateInviteLink,
        _saveBill = saveBill,
        _baseUrl = initialBaseUrl,
        super(const P2pHostInactive());

  final P2pHostSessionRepository _sessionRepository;
  final GenerateGuestInviteLinkUseCase _generateInviteLink;
  final SaveBillUseCase _saveBill;

  StreamSubscription<P2pHostSessionSnapshot>? _snapshotSub;
  Future<void> _pendingStop = Future<void>.value();
  final Map<String, ({String roomId, String secretKey})> _billRoomCredentials =
      {};
  String _baseUrl;
  Bill? _lastBroadcastBill;
  int _sessionGeneration = 0;

  /// Current configured GitHub Pages base URL.
  String get baseUrl => _baseUrl;

  /// Returns cached stable `(roomId, secretKey)` for [billId], if any.
  ({String roomId, String secretKey})? credentialsForBill(String billId) =>
      _billRoomCredentials[billId];

  /// Active or pending [GuestInviteLink] bound to this Host session.
  ///
  /// Available synchronously the instant [startSession] is invoked so the QR
  /// sheet and Host signaling never diverge on `roomId` or `secretKey`.
  GuestInviteLink? get currentInviteLink => switch (state) {
        P2pHostActive(:final snapshot) => snapshot.inviteLink,
        P2pHostStarting(:final inviteLink) => inviteLink,
        _ => null,
      };

  /// Starts hosting a live collaborative table session for [bill] (or updates
  /// the base URL / compressed QR link if already hosting).
  ///
  /// Always reuses the same `(roomId, secretKey)` for a given `bill.id` even
  /// after [stopSession] or reloading the bill from offline history.
  Future<void> startSession({
    required Bill bill,
    String? baseUrl,
  }) async {
    final targetBase = (baseUrl != null && baseUrl.trim().isNotEmpty)
        ? baseUrl.trim()
        : _baseUrl;
    final existingActive =
        state is P2pHostActive ? (state as P2pHostActive).snapshot : null;
    final existingLink = currentInviteLink;
    final cachedCreds = _billRoomCredentials[bill.id];
    final stableRoomId =
        existingLink?.roomId ?? cachedCreds?.roomId ?? bill.p2pRoomId;
    final stableSecretKey =
        existingLink?.secretKey ?? cachedCreds?.secretKey ?? bill.p2pSecretKey;

    final linkResult = _generateInviteLink(
      bill: bill,
      baseUrl: targetBase,
      roomId: stableRoomId,
      secretKey: stableSecretKey,
    );

    switch (linkResult) {
      case Err(:final failure):
        emit(P2pHostError(failure));
        return;
      case Success(:final value):
        _baseUrl = targetBase;
        _billRoomCredentials[bill.id] = (
          roomId: value.roomId,
          secretKey: value.secretKey,
        );
        final billWithRoom = bill.copyWith(
          p2pRoomId: value.roomId,
          p2pSecretKey: value.secretKey,
        );

        if (existingActive != null) {
          // Keep existing WebRTC peers & relays alive while updating link URL.
          emit(
            P2pHostActive(
              snapshot: P2pHostSessionSnapshot(
                inviteLink: value,
                bill: existingActive.bill.copyWith(
                  p2pRoomId: value.roomId,
                  p2pSecretKey: value.secretKey,
                ),
                connectedPublicIds: existingActive.connectedPublicIds,
                connectedRelayCount: existingActive.connectedRelayCount,
                isReconnecting: existingActive.isReconnecting,
              ),
              baseUrl: targetBase,
            ),
          );
          return;
        }

        // Emit P2pHostStarting synchronously with the generated link BEFORE
        // awaiting Nostr/WebRTC setup so the QR modal immediately shares the
        // exact same roomId and secretKey.
        final generation = ++_sessionGeneration;
        emit(P2pHostStarting(inviteLink: value, baseUrl: targetBase));

        final previousCancel = _snapshotSub?.cancel();
        _snapshotSub = null;
        if (previousCancel != null) {
          unawaited(previousCancel.catchError((Object _) {}));
        }
        try {
          await _pendingStop;
        } on Object {
          // Previous teardown errors must not block a fresh session.
        }
        if (generation != _sessionGeneration || isClosed) return;

        _snapshotSub = _sessionRepository.snapshots.listen((snapshot) {
          if (generation != _sessionGeneration || isClosed) return;
          _lastBroadcastBill = snapshot.bill;
          emit(P2pHostActive(snapshot: snapshot, baseUrl: _baseUrl));
        });

        _lastBroadcastBill = billWithRoom;
        final startResult = await _sessionRepository.startHosting(
          inviteLink: value,
          initialBill: billWithRoom,
        );
        if (generation != _sessionGeneration || isClosed) {
          if (state is P2pHostInactive) {
            await _stopHostingSafely();
          }
          return;
        }
        switch (startResult) {
          case Success(:final value):
            emit(P2pHostActive(snapshot: value, baseUrl: _baseUrl));
          case Err(:final failure):
            emit(P2pHostError(failure));
        }
    }
  }

  /// Pushes a local Host edit (price, lock, orphan distribution, etc.) to all
  /// connected guests over `RTCDataChannel`.
  Future<void> syncLocalBill(Bill bill) async {
    if (state is! P2pHostActive) return;
    if (_lastBroadcastBill == bill) return;
    _lastBroadcastBill = bill;
    await _sessionRepository.syncHostBill(bill);
  }

  /// Persists the current [bill] into offline Drift/SQLite before iOS/Android
  /// suspends the app (e.g. when switching to WhatsApp).
  Future<void> handleAppPaused(Bill bill) async {
    if (state is! P2pHostActive) return;
    await _saveBill(bill);
  }

  /// Persists state and launches a fast ICE restart via Nostr signaling when
  /// the Host app returns to foreground (`AppLifecycleState.resumed`).
  Future<void> handleAppResumed(Bill bill) async {
    if (state is! P2pHostActive) return;
    final generation = _sessionGeneration;
    await _saveBill(bill);
    if (generation != _sessionGeneration ||
        isClosed ||
        state is! P2pHostActive) {
      return;
    }
    await _sessionRepository.syncHostBill(bill);
    if (generation != _sessionGeneration ||
        isClosed ||
        state is! P2pHostActive) {
      return;
    }
    await _sessionRepository.resumeHosting();
  }

  /// Closes all guest WebRTC connections, Nostr relays, and releases wake lock.
  ///
  /// Transitions to [P2pHostInactive] immediately so the QR traffic-light
  /// indicator flips red without waiting on remote socket close handshakes.
  Future<void> stopSession() async {
    _sessionGeneration += 1;
    final subCancel = _snapshotSub?.cancel();
    _snapshotSub = null;
    _lastBroadcastBill = null;
    if (!isClosed) {
      emit(const P2pHostInactive());
    }
    final teardown = _teardownSession(subCancel);
    _pendingStop = teardown;
    await teardown;
  }

  Future<void> _teardownSession(Future<void>? subCancel) async {
    if (subCancel != null) {
      unawaited(subCancel.catchError((Object _) {}));
    }
    await _stopHostingSafely();
  }

  Future<void> _stopHostingSafely() async {
    try {
      await _sessionRepository.stopHosting();
    } on Object {
      // Never allow teardown transport errors to crash or resurrect the UI.
    }
  }

  @override
  Future<void> close() async {
    _sessionGeneration += 1;
    final subCancel = _snapshotSub?.cancel();
    _snapshotSub = null;
    await _teardownSession(subCancel);
    return super.close();
  }
}
