import 'dart:async';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/history/data/models/bill_json_codec.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';
import 'package:amitas/features/history/domain/usecases/save_bill_use_case.dart';
import 'package:amitas/features/p2p_session/data/codecs/gzip_base64url_payload_compressor.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:amitas/features/p2p_session/domain/usecases/generate_guest_invite_link_use_case.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_cubit.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_state.dart';
import 'package:test/test.dart';

final class _NoopHistoryRepo implements BillHistoryRepository {
  @override
  Future<Result<void, Failure>> deleteBill(String billId) async =>
      const Success(null);

  @override
  Future<Result<List<SavedBillEntry>, Failure>> getHistory() async =>
      const Success([]);

  @override
  Future<Result<Bill?, Failure>> loadBillById(String billId) async =>
      const Success(null);

  @override
  Future<Result<void, Failure>> saveBill(
    Bill bill, {
    required Money grandTotal,
  }) async =>
      const Success(null);
}

final class _ControllableP2pHostRepo implements P2pHostSessionRepository {
  final _snapshots = StreamController<P2pHostSessionSnapshot>.broadcast();
  Completer<Result<P2pHostSessionSnapshot, Failure>>? startCompleter;
  Completer<void>? stopCompleter;
  bool throwOnStop = false;
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Stream<P2pHostSessionSnapshot> get snapshots => _snapshots.stream;

  @override
  Future<Result<P2pHostSessionSnapshot, Failure>> startHosting({
    required GuestInviteLink inviteLink,
    required Bill initialBill,
  }) {
    startCalls += 1;
    if (startCompleter != null) return startCompleter!.future;
    final snap = P2pHostSessionSnapshot(
      inviteLink: inviteLink,
      bill: initialBill,
      connectedPublicIds: const {},
      connectedRelayCount: 3,
    );
    _snapshots.add(snap);
    return Future.value(Success(snap));
  }

  @override
  Future<Result<void, Failure>> syncHostBill(Bill updatedBill) async =>
      const Success(null);

  @override
  Future<Result<void, Failure>> resumeHosting() async => const Success(null);

  @override
  Future<void> stopHosting() async {
    stopCalls += 1;
    if (throwOnStop) {
      throw StateError('Simulated socket teardown error');
    }
    if (stopCompleter != null) {
      await stopCompleter!.future;
    }
  }

  Future<void> dispose() => _snapshots.close();
}

void main() {
  final sampleBill = Bill(
    id: 'b_health',
    title: 'Bar Prueba',
    createdAt: DateTime.utc(2026, 12, 22),
    items: const [
      BillItem(id: 'i_1', name: 'Caña', totalPrice: Money.fromCents(250)),
    ],
  );
  final sampleLink = GuestInviteLink(
    uri: Uri.parse('https://pelayolt.github.io/Amitas/#room=r1&key=k1&data=d'),
    roomId: 'r1',
    secretKey: 'k1',
    compressedData: 'd',
    rawJsonBytes: 50,
    compressedBytes: 30,
  );

  group('P2pHostState.healthStatus (real traffic-light truthfulness)', () {
    test('reports inactive (red) before starting and offline (red) on error',
        () {
      expect(const P2pHostInactive().healthStatus, P2pHealthStatus.inactive);
      expect(
        const P2pHostError(
          P2pFailure(message: 'Error', code: 'err'),
        ).healthStatus,
        P2pHealthStatus.offline,
      );
    });

    test('reports connecting (yellow) while starting or reconnecting', () {
      expect(
        P2pHostStarting(inviteLink: sampleLink, baseUrl: 'https://example.com')
            .healthStatus,
        P2pHealthStatus.connecting,
      );
      expect(
        P2pHostActive(
          snapshot: P2pHostSessionSnapshot(
            inviteLink: sampleLink,
            bill: sampleBill,
            connectedPublicIds: const {},
            connectedRelayCount: 2,
            isReconnecting: true,
          ),
          baseUrl: 'https://example.com',
        ).healthStatus,
        P2pHealthStatus.connecting,
      );
    });

    test(
        'reports offline (red) when active with 0 relays AND 0 connected '
        'guests, and live (green) ONLY when relays > 0 or guests > 0', () {
      final zeroRelaysZeroGuests = P2pHostActive(
        snapshot: P2pHostSessionSnapshot(
          inviteLink: sampleLink,
          bill: sampleBill,
          connectedPublicIds: const {},
          connectedRelayCount: 0,
        ),
        baseUrl: 'https://example.com',
      );
      expect(zeroRelaysZeroGuests.healthStatus, P2pHealthStatus.offline);

      final relaysReady = P2pHostActive(
        snapshot: P2pHostSessionSnapshot(
          inviteLink: sampleLink,
          bill: sampleBill,
          connectedPublicIds: const {},
          connectedRelayCount: 3,
        ),
        baseUrl: 'https://example.com',
      );
      expect(relaysReady.healthStatus, P2pHealthStatus.live);

      final directGuestEvenIfRelaysClosed = P2pHostActive(
        snapshot: P2pHostSessionSnapshot(
          inviteLink: sampleLink,
          bill: sampleBill,
          connectedPublicIds: const {'p_2'},
          connectedRelayCount: 0,
        ),
        baseUrl: 'https://example.com',
      );
      expect(directGuestEvenIfRelaysClosed.healthStatus, P2pHealthStatus.live);
    });
  });

  group('P2pHostCubit.stopSession immediate red transition & race guard', () {
    test(
        'emits P2pHostInactive (red) immediately even if stopHosting stalls '
        'or throws', () async {
      final repo = _ControllableP2pHostRepo();
      final cubit = P2pHostCubit(
        sessionRepository: repo,
        generateInviteLink: GenerateGuestInviteLinkUseCase(
          compressor: GzipBase64UrlPayloadCompressor(),
        ),
        saveBill: SaveBillUseCase(repository: _NoopHistoryRepo()),
      );

      await cubit.startSession(bill: sampleBill);
      expect(cubit.state.healthStatus, P2pHealthStatus.live);

      // Simulate a slow/hanging socket close.
      repo.stopCompleter = Completer<void>();
      final stopFuture = cubit.stopSession();

      // Must ALREADY be inactive (red) synchronously before teardown ends!
      expect(cubit.state, isA<P2pHostInactive>());
      expect(cubit.state.healthStatus, P2pHealthStatus.inactive);

      repo.stopCompleter!.complete();
      await stopFuture;
      expect(cubit.state, isA<P2pHostInactive>());

      // Even if stopHosting throws, cubit still reaches inactive cleanly.
      repo
        ..stopCompleter = null
        ..throwOnStop = true;
      await cubit.startSession(bill: sampleBill);
      expect(cubit.state.healthStatus, P2pHealthStatus.live);

      await cubit.stopSession();
      expect(cubit.state, isA<P2pHostInactive>());
      expect(cubit.state.healthStatus, P2pHealthStatus.inactive);

      await cubit.close();
      await repo.dispose();
    });

    test(
        'stopping while startSession is still awaiting relays prevents late '
        'green resurrection', () async {
      final repo = _ControllableP2pHostRepo();
      final startCompleter =
          Completer<Result<P2pHostSessionSnapshot, Failure>>();
      repo.startCompleter = startCompleter;

      final cubit = P2pHostCubit(
        sessionRepository: repo,
        generateInviteLink: GenerateGuestInviteLinkUseCase(
          compressor: GzipBase64UrlPayloadCompressor(),
        ),
        saveBill: SaveBillUseCase(repository: _NoopHistoryRepo()),
      );

      final startFuture = cubit.startSession(bill: sampleBill);
      expect(cubit.state.healthStatus, P2pHealthStatus.connecting);
      // Let startSession advance past _pendingStop into startHosting().
      await Future<void>.delayed(Duration.zero);
      expect(repo.startCalls, 1);

      // User cancels while relays are still connecting.
      await cubit.stopSession();
      expect(cubit.state, isA<P2pHostInactive>());

      // Late startHosting resolves afterwards — must NOT flip back to green!
      startCompleter.complete(
        Success(
          P2pHostSessionSnapshot(
            inviteLink: sampleLink,
            bill: sampleBill,
            connectedPublicIds: const {},
            connectedRelayCount: 4,
          ),
        ),
      );
      await startFuture;

      expect(cubit.state, isA<P2pHostInactive>());
      expect(cubit.state.healthStatus, P2pHealthStatus.inactive);
      expect(repo.stopCalls, greaterThanOrEqualTo(2));

      await cubit.close();
      await repo.dispose();
    });

    test(
        'reuses the exact same roomId, secretKey, and URL across stop/restart '
        'and across Drift JSON persistence for the same bill', () async {
      final repo = _ControllableP2pHostRepo();
      final cubit = P2pHostCubit(
        sessionRepository: repo,
        generateInviteLink: GenerateGuestInviteLinkUseCase(
          compressor: GzipBase64UrlPayloadCompressor(),
        ),
        saveBill: SaveBillUseCase(repository: _NoopHistoryRepo()),
      );

      await cubit.startSession(bill: sampleBill);
      final firstLink = cubit.currentInviteLink!;

      // Stop P2P completely and start again for the exact same bill.
      await cubit.stopSession();
      expect(cubit.state, isA<P2pHostInactive>());

      await cubit.startSession(bill: sampleBill);
      final secondLink = cubit.currentInviteLink!;

      expect(secondLink.roomId, firstLink.roomId);
      expect(secondLink.secretKey, firstLink.secretKey);
      expect(secondLink.urlString, firstLink.urlString);

      // Persist bill with attached credentials via BillJsonCodec and reopen in
      // a fresh P2pHostCubit instance (simulating app restart + History load).
      const codec = BillJsonCodec();
      final persistedBill = codec.decode(
        codec.encode(
          sampleBill.copyWith(
            p2pRoomId: firstLink.roomId,
            p2pSecretKey: firstLink.secretKey,
          ),
        ),
      );
      final freshCubit = P2pHostCubit(
        sessionRepository: repo,
        generateInviteLink: GenerateGuestInviteLinkUseCase(
          compressor: GzipBase64UrlPayloadCompressor(),
        ),
        saveBill: SaveBillUseCase(repository: _NoopHistoryRepo()),
      );
      await freshCubit.startSession(bill: persistedBill);
      final reloadedLink = freshCubit.currentInviteLink!;

      expect(reloadedLink.roomId, firstLink.roomId);
      expect(reloadedLink.secretKey, firstLink.secretKey);
      expect(reloadedLink.urlString, firstLink.urlString);

      // A different bill still gets its own distinct roomId & secretKey.
      final otherBill = sampleBill.copyWith(id: 'b_other_table');
      await freshCubit.stopSession();
      await freshCubit.startSession(bill: otherBill);
      final otherLink = freshCubit.currentInviteLink!;
      expect(otherLink.roomId, isNot(firstLink.roomId));
      expect(otherLink.secretKey, isNot(firstLink.secretKey));

      await freshCubit.close();
      await cubit.close();
      await repo.dispose();
    });
  });
}
