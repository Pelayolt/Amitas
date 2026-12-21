import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/set_item_claim_use_case.dart';
import 'package:amitas/features/p2p_session/domain/entities/p2p_protocol_message.dart';

/// Output emitted by [HostProtocolEngine] after processing a guest event or
/// local host mutation.
final class ProtocolProcessingOutcome {
  /// Creates a [ProtocolProcessingOutcome].
  ProtocolProcessingOutcome({
    required this.bill,
    required this.shouldBroadcastSync,
    this.assignedPublicId,
    this.replacedPeerId,
    this.ackedActionIds = const [],
    List<ActionRejectedMessage> rejections = const [],
    this.lockBroadcast,
  }) : rejections = List<ActionRejectedMessage>.unmodifiable(rejections);

  /// Latest authoritative [Bill] on the Host.
  final Bill bill;

  /// Whether the Host should broadcast fresh `STATE_SYNC` packets to connected
  /// peers.
  final bool shouldBroadcastSync;

  /// Public ID resolved for the acting peer (if any).
  final String? assignedPublicId;

  /// Previous stale transport `peerId` superseded by a reconnecting guest so
  /// the adapter can close its dead `RTCPeerConnection` immediately.
  final String? replacedPeerId;

  /// Action UUIDs accepted/deduplicated during this call.
  final List<String> ackedActionIds;

  /// Rejections to deliver directly back to the acting peer.
  final List<ActionRejectedMessage> rejections;

  /// Optional dedicated `LOCK_BILL` signal when lock status changed.
  final LockBillMessage? lockBroadcast;
}

/// 100 % Pure Dart Single-Source-of-Truth Host state machine for Mode 2 P2P.
///
/// Enforces every critical distributed-systems invariant:
/// - **Domain vs. transport decoupling:** tracks `peerId <-> clientId <->
///   publicId` separately so reconnects swap only the broken transport channel
///   without duplicating participants.
/// - **Strict identity privacy:** private `clientId`s are NEVER placed in
///   `Bill.participants` or `STATE_SYNC`; peers only see short public IDs
///   (`p_1`, `p_2`, ...).
/// - **Idempotent declarative actions:** deduplicates `actionId`s and applies
///   `SET_CLAIM` declaratively through [SetItemClaimUseCase].
/// - **WhatsApp -> Safari/Chrome profile recovery:** lets an anonymous browser
///   safely reclaim a currently disconnected `publicId` via `CLAIM_PROFILE`.
final class HostProtocolEngine {
  /// Creates a [HostProtocolEngine] initialized with [initialBill].
  HostProtocolEngine({
    required Bill initialBill,
    SetItemClaimUseCase setItemClaim = const SetItemClaimUseCase(),
  })  : _bill = initialBill,
        _setItemClaim = setItemClaim;

  final SetItemClaimUseCase _setItemClaim;

  Bill _bill;
  int _sequence = 0;

  // Private identity <-> domain publicId maps (never broadcast).
  final Map<String, String> _clientIdToPublicId = {};
  final Map<String, String> _publicIdToClientId = {};

  // Active transport peerId <-> domain publicId maps.
  final Map<String, String> _peerIdToPublicId = {};
  final Map<String, String> _publicIdToPeerId = {};

  // Processed actionIds for strict replay deduplication.
  final Set<String> _appliedActionIds = {};

  /// Current authoritative [Bill] on the Host.
  Bill get currentBill => _bill;

  /// Monotonically increasing sequence counter for `STATE_SYNC`.
  int get sequence => _sequence;

  /// Currently connected guest `publicId`s.
  Set<String> get connectedGuestPublicIds =>
      Set<String>.unmodifiable(_publicIdToPeerId.keys);

  /// Currently connected transport `peerId`s.
  Set<String> get connectedPeerIds =>
      Set<String>.unmodifiable(_peerIdToPublicId.keys);

  /// Returns the public ID currently bound to transport [peerId], if joined.
  String? publicIdForPeer(String peerId) => _peerIdToPublicId[peerId];

  /// Replaces the Host's authoritative bill with [nextBill] after a local Host
  /// edit (e.g. editing OCR price, distributing orphans, toggling lock,
  /// adding/removing participants) and bumps the sync sequence.
  ProtocolProcessingOutcome updateHostBill(Bill nextBill) {
    final lockChanged = nextBill.isLocked != _bill.isLocked;
    _bill = nextBill;
    _sequence += 1;

    // Clean up bindings for any participant the Host explicitly removed.
    final validPublicIds = {for (final p in _bill.participants) p.id};
    final removedPublicIds = _publicIdToClientId.keys
        .where((id) => !validPublicIds.contains(id))
        .toList();
    for (final publicId in removedPublicIds) {
      final clientId = _publicIdToClientId.remove(publicId);
      if (clientId != null) _clientIdToPublicId.remove(clientId);
      final peerId = _publicIdToPeerId.remove(publicId);
      if (peerId != null) _peerIdToPublicId.remove(peerId);
    }

    return ProtocolProcessingOutcome(
      bill: _bill,
      shouldBroadcastSync: true,
      lockBroadcast:
          lockChanged ? LockBillMessage(locked: _bill.isLocked) : null,
    );
  }

  /// Processes an inbound [message] received over transport [peerId].
  ProtocolProcessingOutcome handlePeerMessage({
    required String peerId,
    required P2pProtocolMessage message,
  }) {
    return switch (message) {
      JoinMessage() => _handleJoin(peerId, message),
      SetClaimMessage(:final action) => _handleSetClaim(peerId, action),
      UpdateProfileMessage() => _handleUpdateProfile(peerId, message),
      ClaimProfileMessage() => _handleClaimProfile(peerId, message),
      LockBillMessage() ||
      StateSyncMessage() ||
      ActionRejectedMessage() =>
        ProtocolProcessingOutcome(
          bill: _bill,
          shouldBroadcastSync: false,
        ),
    };
  }

  /// Marks transport [peerId] as disconnected while preserving their domain
  /// identity (`clientId <-> publicId`) and claims so they can reconnect or
  /// recover their profile cleanly.
  ProtocolProcessingOutcome handlePeerDisconnected(String peerId) {
    final publicId = _peerIdToPublicId.remove(peerId);
    if (publicId == null) {
      return ProtocolProcessingOutcome(
        bill: _bill,
        shouldBroadcastSync: false,
      );
    }
    if (_publicIdToPeerId[publicId] == peerId) {
      _publicIdToPeerId.remove(publicId);
    }
    _sequence += 1;
    return ProtocolProcessingOutcome(
      bill: _bill,
      shouldBroadcastSync: true,
    );
  }

  /// Builds a privacy-safe [StateSyncMessage] personalized for [peerId]
  /// (includes their own `yourPublicId` and [ackedActionIds], never exposing
  /// any private `clientId`).
  StateSyncMessage buildStateSyncForPeer(
    String peerId, {
    List<String> ackedActionIds = const [],
  }) {
    final snapshots = [
      for (final participant in _bill.participants)
        PublicParticipantSnapshot(
          publicId: participant.id,
          name: participant.name,
          colorIndex: participant.colorIndex,
          isHost: participant.isHost,
          connected: participant.isHost ||
              _publicIdToPeerId.containsKey(participant.id),
        ),
    ];

    return StateSyncMessage(
      seq: _sequence,
      bill: _bill,
      participants: snapshots,
      yourPublicId: _peerIdToPublicId[peerId],
      ackedActionIds: ackedActionIds,
    );
  }

  ProtocolProcessingOutcome _handleJoin(String peerId, JoinMessage msg) {
    var publicId = _clientIdToPublicId[msg.clientId];
    String? replacedPeerId;

    if (publicId != null && _bill.findParticipantById(publicId) != null) {
      // Known returning clientId (F5 reload or ICE restart): swap broken
      // transport channel cleanly while preserving domain participant & claims.
      replacedPeerId = _bindTransport(peerId: peerId, publicId: publicId);

      // Update display name/color if the guest provided a non-empty update and
      // bill is not locked.
      final existing = _bill.findParticipantById(publicId)!;
      final cleanName = msg.name.trim();
      if (!_bill.isLocked &&
          ((cleanName.isNotEmpty && cleanName != existing.name) ||
              msg.colorIndex != existing.colorIndex)) {
        _replaceParticipant(
          existing.copyWith(
            name: cleanName.isNotEmpty ? cleanName : existing.name,
            colorIndex: msg.colorIndex,
          ),
        );
      }
    } else {
      // Brand new guest joining the room.
      publicId = _allocatePublicId();
      final displayName = msg.name.trim().isNotEmpty
          ? msg.name.trim()
          : 'Invitado ${_bill.participants.length + 1}';
      final participant = Participant(
        id: publicId,
        name: displayName,
        colorIndex: msg.colorIndex.abs() % 10,
      );
      _bill = _bill.copyWith(
        participants: [..._bill.participants, participant],
      );
      _clientIdToPublicId[msg.clientId] = publicId;
      _publicIdToClientId[publicId] = msg.clientId;
      replacedPeerId = _bindTransport(peerId: peerId, publicId: publicId);
    }

    // Drain queued pendingActions idempotently in arrival order.
    final acked = <String>[];
    final rejections = <ActionRejectedMessage>[];
    for (final action in msg.pendingActions) {
      final rejection = _applyDeclarativeAction(publicId, action);
      if (rejection != null) {
        rejections.add(rejection);
      } else {
        acked.add(action.actionId);
      }
    }

    _sequence += 1;
    return ProtocolProcessingOutcome(
      bill: _bill,
      shouldBroadcastSync: true,
      assignedPublicId: publicId,
      replacedPeerId: replacedPeerId,
      ackedActionIds: acked,
      rejections: rejections,
    );
  }

  ProtocolProcessingOutcome _handleSetClaim(
    String peerId,
    DeclarativeClaimAction action,
  ) {
    final publicId = _peerIdToPublicId[peerId];
    if (publicId == null) {
      return ProtocolProcessingOutcome(
        bill: _bill,
        shouldBroadcastSync: false,
        rejections: [
          ActionRejectedMessage(
            actionId: action.actionId,
            code: 'peer_not_joined',
            message: 'Debes unirte a la mesa antes de marcar platos.',
          ),
        ],
      );
    }

    final rejection = _applyDeclarativeAction(publicId, action);
    if (rejection != null) {
      return ProtocolProcessingOutcome(
        bill: _bill,
        shouldBroadcastSync: true,
        assignedPublicId: publicId,
        rejections: [rejection],
      );
    }

    _sequence += 1;
    return ProtocolProcessingOutcome(
      bill: _bill,
      shouldBroadcastSync: true,
      assignedPublicId: publicId,
      ackedActionIds: [action.actionId],
    );
  }

  ProtocolProcessingOutcome _handleUpdateProfile(
    String peerId,
    UpdateProfileMessage msg,
  ) {
    final publicId = _peerIdToPublicId[peerId];
    if (publicId == null) {
      return ProtocolProcessingOutcome(
        bill: _bill,
        shouldBroadcastSync: false,
      );
    }

    final existing = _bill.findParticipantById(publicId);
    if (existing == null || _bill.isLocked) {
      return ProtocolProcessingOutcome(
        bill: _bill,
        shouldBroadcastSync: false,
      );
    }

    final cleanName = msg.name.trim();
    _replaceParticipant(
      existing.copyWith(
        name: cleanName.isNotEmpty ? cleanName : existing.name,
        colorIndex: msg.colorIndex.abs() % 10,
      ),
    );
    _sequence += 1;
    return ProtocolProcessingOutcome(
      bill: _bill,
      shouldBroadcastSync: true,
      assignedPublicId: publicId,
    );
  }

  ProtocolProcessingOutcome _handleClaimProfile(
    String peerId,
    ClaimProfileMessage msg,
  ) {
    final target = _bill.findParticipantById(msg.targetPublicId);
    if (target == null || target.isHost) {
      return ProtocolProcessingOutcome(
        bill: _bill,
        shouldBroadcastSync: false,
        rejections: const [
          ActionRejectedMessage(
            actionId: '',
            code: 'profile_not_recoverable',
            message: 'El perfil seleccionado no se puede recuperar.',
          ),
        ],
      );
    }

    // Security guard: never hijack an actively connected guest!
    if (_publicIdToPeerId.containsKey(target.id)) {
      return ProtocolProcessingOutcome(
        bill: _bill,
        shouldBroadcastSync: false,
        rejections: const [
          ActionRejectedMessage(
            actionId: '',
            code: 'profile_already_connected',
            message: 'Ese comensal ya está conectado actualmente.',
          ),
        ],
      );
    }

    // If this peer had already created an empty temporary guest profile on
    // initial connect, remove that unused stub cleanly if it has no claims.
    final currentPublicId = _peerIdToPublicId[peerId];
    if (currentPublicId != null && currentPublicId != target.id) {
      final hasClaims = _bill.claims.any(
        (c) => c.participantId == currentPublicId,
      );
      if (!hasClaims) {
        final oldClient = _publicIdToClientId.remove(currentPublicId);
        if (oldClient != null) _clientIdToPublicId.remove(oldClient);
        _publicIdToPeerId.remove(currentPublicId);
        _bill = _bill.copyWith(
          participants: _bill.participants
              .where((p) => p.id != currentPublicId)
              .toList(),
        );
      }
    }

    // Re-map target publicId to the new browser's clientId & transport peerId.
    final previousClientId = _publicIdToClientId[target.id];
    if (previousClientId != null) {
      _clientIdToPublicId.remove(previousClientId);
    }
    _clientIdToPublicId[msg.clientId] = target.id;
    _publicIdToClientId[target.id] = msg.clientId;
    _bindTransport(peerId: peerId, publicId: target.id);

    _sequence += 1;
    return ProtocolProcessingOutcome(
      bill: _bill,
      shouldBroadcastSync: true,
      assignedPublicId: target.id,
    );
  }

  ActionRejectedMessage? _applyDeclarativeAction(
    String publicId,
    DeclarativeClaimAction action,
  ) {
    if (_appliedActionIds.contains(action.actionId)) {
      // Exact replay deduplication: already applied, return clean ACK.
      return null;
    }

    final result = _setItemClaim(
      bill: _bill,
      itemId: action.itemId,
      participantId: publicId,
      selected: action.selected,
      shares: action.shares,
    );

    return switch (result) {
      Success(:final value) => () {
          _bill = value;
          _appliedActionIds.add(action.actionId);
          return null;
        }(),
      Err(:final failure) => ActionRejectedMessage(
          actionId: action.actionId,
          code: failure.code,
          message: failure.message,
        ),
    };
  }

  String? _bindTransport({
    required String peerId,
    required String publicId,
  }) {
    final oldPeerId = _publicIdToPeerId[publicId];
    String? replaced;
    if (oldPeerId != null && oldPeerId != peerId) {
      _peerIdToPublicId.remove(oldPeerId);
      replaced = oldPeerId;
    }
    _publicIdToPeerId[publicId] = peerId;
    _peerIdToPublicId[peerId] = publicId;
    return replaced;
  }

  void _replaceParticipant(Participant updated) {
    _bill = _bill.copyWith(
      participants: [
        for (final p in _bill.participants)
          if (p.id == updated.id) updated else p,
      ],
    );
  }

  String _allocatePublicId() {
    var maxNum = 0;
    for (final p in _bill.participants) {
      final match = RegExp(r'^p_(\d+)$').firstMatch(p.id);
      if (match != null) {
        final n = int.tryParse(match.group(1)!) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    return 'p_${maxNum + 1}';
  }
}
