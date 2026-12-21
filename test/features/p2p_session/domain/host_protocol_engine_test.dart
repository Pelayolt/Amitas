import 'dart:convert';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';
import 'package:amitas/features/history/domain/usecases/save_bill_use_case.dart';
import 'package:amitas/features/p2p_session/data/adapters/in_memory_p2p_host_session_adapter.dart';
import 'package:amitas/features/p2p_session/data/codecs/gzip_base64url_payload_compressor.dart';
import 'package:amitas/features/p2p_session/domain/entities/p2p_protocol_message.dart';
import 'package:amitas/features/p2p_session/domain/services/host_protocol_engine.dart';
import 'package:amitas/features/p2p_session/domain/usecases/generate_guest_invite_link_use_case.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_cubit.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_state.dart';
import 'package:test/test.dart';

final class _RecordingHistoryRepo implements BillHistoryRepository {
  int saveCount = 0;

  @override
  Future<Result<void, Failure>> saveBill(
    Bill bill, {
    required Money grandTotal,
  }) async {
    saveCount += 1;
    return const Success(null);
  }

  @override
  Future<Result<List<SavedBillEntry>, Failure>> getHistory() async =>
      const Success([]);

  @override
  Future<Result<Bill?, Failure>> loadBillById(String billId) async =>
      const Success(null);

  @override
  Future<Result<void, Failure>> deleteBill(String billId) async =>
      const Success(null);
}

void main() {
  final now = DateTime.utc(2026, 12, 21, 17);

  Bill buildInitialBill() {
    return Bill(
      id: 'p2p_bill_1',
      title: 'Pulpería O Faro',
      createdAt: now,
      participants: const [
        Participant(id: 'p_1', name: 'Ana', colorIndex: 0, isHost: true),
      ],
      items: const [
        BillItem(
          id: 'i_1',
          name: 'Pulpo á feira',
          totalPrice: Money.fromCents(1950),
        ),
        BillItem(
          id: 'i_2',
          name: 'Caña Estrella',
          quantity: 4,
          totalPrice: Money.fromCents(1000),
        ),
      ],
    );
  }

  group('HostProtocolEngine — Identity, Privacy, Idempotency & Recovery', () {
    test(
        'never leaks private clientId in STATE_SYNC and assigns short '
        'publicId', () {
      final engine = HostProtocolEngine(initialBill: buildInitialBill());
      const secretClientId = 'private-uuid-brais-9999';

      final outcome = engine.handlePeerMessage(
        peerId: 'transport_1',
        message: JoinMessage(
          clientId: secretClientId,
          name: 'Brais',
          colorIndex: 2,
          pendingActions: const [
            DeclarativeClaimAction(
              actionId: 'act_1',
              itemId: 'i_1',
              selected: true,
            ),
          ],
        ),
      );

      expect(outcome.assignedPublicId, 'p_2');
      expect(outcome.ackedActionIds, ['act_1']);
      expect(
        outcome.bill.sharesFor(itemId: 'i_1', participantId: 'p_2'),
        1,
      );

      final sync = engine.buildStateSyncForPeer(
        'transport_1',
        ackedActionIds: outcome.ackedActionIds,
      );
      final encodedSync = jsonEncode(sync.toJson());
      // Privacy invariant: private clientId MUST NEVER appear in STATE_SYNC.
      expect(encodedSync, isNot(contains(secretClientId)));
      expect(sync.yourPublicId, 'p_2');
      expect(sync.participants.map((p) => p.publicId).toList(), ['p_1', 'p_2']);
    });

    test('swaps broken channel on F5 reconnect and deduplicates replays', () {
      final engine = HostProtocolEngine(initialBill: buildInitialBill());
      const clientId = 'uuid-carmen';

      // Initial join + claim on transport_a
      engine
        ..handlePeerMessage(
          peerId: 'transport_a',
          message: JoinMessage(
            clientId: clientId,
            name: 'Carmen',
            colorIndex: 3,
          ),
        )
        ..handlePeerMessage(
          peerId: 'transport_a',
          message: const SetClaimMessage(
            DeclarativeClaimAction(
              actionId: 'act_c1',
              itemId: 'i_2',
              selected: true,
              shares: 2,
            ),
          ),
        )
        // Transport drops (F5 reload or Host paused in WhatsApp)
        ..handlePeerDisconnected('transport_a');

      expect(engine.connectedGuestPublicIds, isEmpty);
      expect(engine.currentBill.participants, hasLength(2));

      // Reconnect on new transport_b with duplicate act_c1 + new act_c2
      final reconnect = engine.handlePeerMessage(
        peerId: 'transport_b',
        message: JoinMessage(
          clientId: clientId,
          name: 'Carmen',
          colorIndex: 3,
          pendingActions: const [
            DeclarativeClaimAction(
              actionId: 'act_c1',
              itemId: 'i_2',
              selected: true,
              shares: 2,
            ),
            DeclarativeClaimAction(
              actionId: 'act_c2',
              itemId: 'i_1',
              selected: true,
            ),
          ],
        ),
      );

      // Same participant p_2 preserved (no duplicate!), both actions ACKed.
      expect(reconnect.assignedPublicId, 'p_2');
      expect(reconnect.bill.participants, hasLength(2));
      expect(reconnect.ackedActionIds, ['act_c1', 'act_c2']);
      expect(
        reconnect.bill.sharesFor(itemId: 'i_2', participantId: 'p_2'),
        2,
      );
      expect(
        reconnect.bill.sharesFor(itemId: 'i_1', participantId: 'p_2'),
        1,
      );
      expect(engine.connectedGuestPublicIds, {'p_2'});

      // Reconnecting over transport_c while transport_b is still zombie-bound
      // reports replacedPeerId so the WebRTC adapter can close it immediately.
      final zombieSwap = engine.handlePeerMessage(
        peerId: 'transport_c',
        message: JoinMessage(
          clientId: clientId,
          name: 'Carmen',
          colorIndex: 3,
        ),
      );
      expect(zombieSwap.assignedPublicId, 'p_2');
      expect(zombieSwap.replacedPeerId, 'transport_b');
    });

    test(
        'supports WhatsApp -> Safari/Chrome CLAIM_PROFILE while blocking '
        'hijack', () {
      final engine = HostProtocolEngine(initialBill: buildInitialBill())
        // Guest joins inside WhatsApp browser, marks dish, then disconnects.
        ..handlePeerMessage(
          peerId: 'wa_peer',
          message: JoinMessage(
            clientId: 'wa_client_id',
            name: 'Diego',
            colorIndex: 4,
            pendingActions: const [
              DeclarativeClaimAction(
                actionId: 'wa_1',
                itemId: 'i_1',
                selected: true,
              ),
            ],
          ),
        )
        ..handlePeerDisconnected('wa_peer')
        // Another browser (Safari, fresh localStorage) opens the room.
        ..handlePeerMessage(
          peerId: 'safari_peer',
          message: JoinMessage(
            clientId: 'safari_client_id',
            name: '',
            colorIndex: 1,
          ),
        );
      expect(engine.currentBill.participants, hasLength(3));

      final recovered = engine.handlePeerMessage(
        peerId: 'safari_peer',
        message: const ClaimProfileMessage(
          clientId: 'safari_client_id',
          targetPublicId: 'p_2',
        ),
      );
      expect(recovered.assignedPublicId, 'p_2');
      expect(recovered.rejections, isEmpty);
      expect(recovered.bill.participants.map((p) => p.id).toList(), [
        'p_1',
        'p_2',
      ]);
      expect(
        recovered.bill.sharesFor(itemId: 'i_1', participantId: 'p_2'),
        1,
      );

      // A third peer CANNOT hijack actively connected p_2!
      final hijackAttempt = engine.handlePeerMessage(
        peerId: 'attacker_peer',
        message: const ClaimProfileMessage(
          clientId: 'attacker_client',
          targetPublicId: 'p_2',
        ),
      );
      expect(hijackAttempt.rejections, hasLength(1));
      expect(
        hijackAttempt.rejections.single.code,
        'profile_already_connected',
      );
    });

    test('rejects claims when bill is locked or perUnit capacity exceeded', () {
      final engine = HostProtocolEngine(initialBill: buildInitialBill())
        ..handlePeerMessage(
          peerId: 'peer_1',
          message: JoinMessage(clientId: 'c1', name: 'Elena', colorIndex: 5),
        );

      // Exceeding 4x Cañas returns ACTION_REJECTED
      final overflow = engine.handlePeerMessage(
        peerId: 'peer_1',
        message: const SetClaimMessage(
          DeclarativeClaimAction(
            actionId: 'ov_1',
            itemId: 'i_2',
            selected: true,
            shares: 5,
          ),
        ),
      );
      expect(overflow.rejections.single.code, 'exceeds_item_quantity');

      // Host locks bill -> emits LOCK_BILL broadcast and rejects new claims
      final lockOutcome = engine.updateHostBill(
        engine.currentBill.copyWith(isLocked: true),
      );
      expect(lockOutcome.lockBroadcast?.locked, isTrue);

      final lockedClaim = engine.handlePeerMessage(
        peerId: 'peer_1',
        message: const SetClaimMessage(
          DeclarativeClaimAction(
            actionId: 'lk_1',
            itemId: 'i_1',
            selected: true,
          ),
        ),
      );
      expect(lockedClaim.rejections.single.code, 'bill_locked');
    });
  });

  group('P2pHostCubit — Lifecycle resilience & auto-save', () {
    test('persists on pause, triggers ICE restart on resume, and merges claims',
        () async {
      final adapter = InMemoryP2pHostSessionAdapter();
      final historyRepo = _RecordingHistoryRepo();
      final cubit = P2pHostCubit(
        sessionRepository: adapter,
        generateInviteLink: GenerateGuestInviteLinkUseCase(
          compressor: GzipBase64UrlPayloadCompressor(),
        ),
        saveBill: SaveBillUseCase(repository: historyRepo),
      );

      final initialBill = buildInitialBill();
      await cubit.startSession(bill: initialBill);
      expect(cubit.state, isA<P2pHostActive>());

      // Remote guest joins and claims Pulpo -> snapshot updates Bill!
      adapter.simulatePeerMessage(
        peerId: 'peer_guest',
        message: JoinMessage(
          clientId: 'guest_uuid',
          name: 'Félix',
          colorIndex: 6,
          pendingActions: const [
            DeclarativeClaimAction(
              actionId: 'g_1',
              itemId: 'i_1',
              selected: true,
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final active = cubit.state as P2pHostActive;
      expect(active.snapshot.connectedGuestCount, 1);
      expect(active.snapshot.bill.participants, hasLength(2));

      // App switches to WhatsApp -> paused saves locally -> resumed triggers
      // ICE restart via resumeHosting().
      await cubit.handleAppPaused(active.snapshot.bill);
      expect(historyRepo.saveCount, 1);

      await cubit.handleAppResumed(active.snapshot.bill);
      expect(historyRepo.saveCount, 2);
      expect(adapter.resumeCallCount, 1);

      await cubit.stopSession();
      expect(cubit.state, isA<P2pHostInactive>());
      await cubit.close();
    });
  });
}
