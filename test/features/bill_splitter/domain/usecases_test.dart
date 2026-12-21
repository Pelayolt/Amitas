import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/equal_split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/calculate_bill_split_use_case.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/distribute_unassigned_items_use_case.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/set_item_claim_use_case.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 21, 15, 30);

  const alice = Participant(
    id: 'p_1',
    name: 'Ana García',
    colorIndex: 0,
    isHost: true,
  );
  const bob = Participant(id: 'p_2', name: 'Brais', colorIndex: 1);
  const carlos = Participant(id: 'p_3', name: 'Carlos', colorIndex: 2);

  group('SetItemClaimUseCase (idempotent SET_CLAIM)', () {
    const useCase = SetItemClaimUseCase();

    test('is strictly idempotent on repeated selected=true and selected=false',
        () {
      final bill = Bill(
        id: 'u_1',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Pulpo',
            totalPrice: Money.fromCents(1800),
          ),
        ],
      );

      final once = useCase(
        bill: bill,
        itemId: 'i_1',
        participantId: 'p_1',
        selected: true,
        shares: 2,
      ).valueOrNull!;
      final twice = useCase(
        bill: once,
        itemId: 'i_1',
        participantId: 'p_1',
        selected: true,
        shares: 2,
      ).valueOrNull!;

      expect(twice, equals(once));
      expect(twice.sharesFor(itemId: 'i_1', participantId: 'p_1'), 2);

      final removedOnce = useCase(
        bill: twice,
        itemId: 'i_1',
        participantId: 'p_1',
        selected: false,
      ).valueOrNull!;
      final removedTwice = useCase(
        bill: removedOnce,
        itemId: 'i_1',
        participantId: 'p_1',
        selected: false,
      ).valueOrNull!;

      expect(removedTwice, equals(removedOnce));
      expect(removedTwice.claims, isEmpty);
    });

    test('rejects mutations when bill is locked', () {
      final lockedBill = Bill(
        id: 'u_2',
        createdAt: now,
        participants: const [alice],
        items: const [
          BillItem(id: 'i_1', name: 'Pan', totalPrice: Money.fromCents(200)),
        ],
        isLocked: true,
      );

      final result = useCase(
        bill: lockedBill,
        itemId: 'i_1',
        participantId: 'p_1',
        selected: true,
      );

      expect(result.failureOrNull, const DomainFailure.billLocked());
    });

    test('enforces unit capacity on perUnit grouped items', () {
      final bill = Bill(
        id: 'u_3',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Cañas',
            quantity: 4,
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1', shares: 2),
        ],
      );

      final invalid = useCase(
        bill: bill,
        itemId: 'i_1',
        participantId: 'p_2',
        selected: true,
        shares: 3,
      );
      expect(invalid.failureOrNull?.code, 'exceeds_item_quantity');

      final valid = useCase(
        bill: bill,
        itemId: 'i_1',
        participantId: 'p_2',
        selected: true,
        shares: 2,
      );
      expect(valid.isSuccess, isTrue);
    });
  });

  group('DistributeUnassignedItemsUseCase (Host superpower)', () {
    const distributeUseCase = DistributeUnassignedItemsUseCase();
    const calculateUseCase = CalculateBillSplitUseCase();

    test('distributes unclaimed and partially claimed perUnit items cleanly',
        () {
      final bill = Bill(
        id: 'u_4',
        createdAt: now,
        participants: const [alice, bob, carlos],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Pan y servicio',
            totalPrice: Money.fromCents(600),
          ),
          BillItem(
            id: 'i_2',
            name: 'Cañas',
            quantity: 4,
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          // 3 of 4 cañas claimed -> 1 orphan caña (2,50 €) left to split by 3.
          ItemClaim(itemId: 'i_2', participantId: 'p_1', shares: 2),
          ItemClaim(itemId: 'i_2', participantId: 'p_2'),
        ],
      );

      final updated = distributeUseCase(bill).valueOrNull!;
      final summary = calculateUseCase(updated).valueOrNull!;

      expect(summary.isFullyAssigned, isTrue);
      expect(summary.unassignedTotal, const Money.zero());
      expect(summary.grandTotal, const Money.fromCents(1600));

      // Pan: 2,00 € each.
      // Cañas: Alice 5,00 + 0,83 = 5,83; Bob 2,50 + 0,83 = 3,33;
      // Carlos 0 + 0,84 = 0,84 (remainder 1/3 goes to Carlos or fair order).
      // Total across all 3 = 16,00 €.
      final aliceTotal = summary.shareForParticipant('p_1')!.total.cents;
      final bobTotal = summary.shareForParticipant('p_2')!.total.cents;
      final carlosTotal = summary.shareForParticipant('p_3')!.total.cents;
      expect(aliceTotal + bobTotal + carlosTotal, 1600);
      expect(aliceTotal, inInclusiveRange(783, 784));
      expect(bobTotal, inInclusiveRange(533, 534));
      expect(carlosTotal, inInclusiveRange(283, 284));
    });

    test('simplifies resulting shares by GCD when evenly divisible', () {
      final bill = Bill(
        id: 'u_5',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Cañas',
            quantity: 4,
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          // Alice has 2, 2 remaining -> Alice gets 3/4, Bob gets 1/4.
          ItemClaim(itemId: 'i_1', participantId: 'p_1', shares: 2),
        ],
      );

      final updated = distributeUseCase(bill).valueOrNull!;
      expect(updated.sharesFor(itemId: 'i_1', participantId: 'p_1'), 3);
      expect(updated.sharesFor(itemId: 'i_1', participantId: 'p_2'), 1);

      final summary = calculateUseCase(updated).valueOrNull!;
      expect(
        summary.shareForParticipant('p_1')!.total,
        const Money.fromCents(750),
      );
      expect(
        summary.shareForParticipant('p_2')!.total,
        const Money.fromCents(250),
      );
    });

    test('fails cleanly on locked bill or empty participants', () {
      final emptyBill = Bill(id: 'u_6', createdAt: now);
      expect(
        distributeUseCase(emptyBill).failureOrNull?.code,
        'no_participants',
      );

      final lockedBill = Bill(
        id: 'u_7',
        createdAt: now,
        participants: const [alice],
        isLocked: true,
      );
      expect(
        distributeUseCase(lockedBill).failureOrNull,
        const DomainFailure.billLocked(),
      );
    });
  });

  group('CalculateBillSplitUseCase & Entity helpers', () {
    test('switches cleanly between ByItem and Equal strategies', () {
      const useCase = CalculateBillSplitUseCase();
      final bill = Bill(
        id: 'u_8',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(id: 'i_1', name: 'Cena', totalPrice: Money.fromCents(2000)),
        ],
        receiptReportedTotal: const Money.fromCents(2150),
      );

      expect(bill.receiptTotalDiscrepancy, const Money.fromCents(-150));

      final byItem = useCase(bill).valueOrNull!;
      expect(byItem.strategyId, 'by_item');
      expect(byItem.unassignedTotal, const Money.fromCents(2000));

      final equal = useCase(
        bill,
        strategy: const EqualSplitStrategy(),
      ).valueOrNull!;
      expect(equal.strategyId, 'equal');
      expect(equal.isFullyAssigned, isTrue);
      expect(
        equal.shareForParticipant('p_1')!.total,
        const Money.fromCents(1000),
      );
    });

    test('Participant.initials handles multi-word, single, empty, and emoji',
        () {
      expect(alice.initials, 'AG');
      expect(bob.initials, 'B');
      expect(
        const Participant(id: 'p_x', name: '   ', colorIndex: 0).initials,
        '?',
      );
      expect(
        const Participant(id: 'p_e', name: '🍕 Pizza', colorIndex: 0).initials,
        '🍕P',
      );
    });
  });
}
