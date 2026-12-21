import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/by_item_split_strategy.dart';
import 'package:test/test.dart';

void main() {
  const strategy = ByItemSplitStrategy();
  final now = DateTime.utc(2026, 12, 21, 15, 30);

  const alice = Participant(
    id: 'p_1',
    name: 'Alice',
    colorIndex: 0,
    isHost: true,
  );
  const bob = Participant(id: 'p_2', name: 'Bob', colorIndex: 1);
  const carlos = Participant(id: 'p_3', name: 'Carlos', colorIndex: 2);

  void expectAccountingInvariants(BillSplitSummary summary) {
    expect(
      summary.itemsSubtotal + summary.discountTotal + summary.tipTotal,
      summary.grandTotal,
    );
    expect(
      summary.assignedTotal + summary.unassignedTotal,
      summary.grandTotal,
    );
    expect(
      summary.unassignedItemsSubtotal +
          summary.unassignedDiscountShare +
          summary.unassignedTipShare,
      summary.unassignedTotal,
    );

    final sumParticipantTotals = summary.participantShares.fold<int>(
      0,
      (sum, share) => sum + share.total.cents,
    );
    expect(sumParticipantTotals, summary.assignedTotal.cents);

    final sumParticipantItems = summary.participantShares.fold<int>(
      0,
      (sum, share) => sum + share.itemsSubtotal.cents,
    );
    expect(
      sumParticipantItems + summary.unassignedItemsSubtotal.cents,
      summary.itemsSubtotal.cents,
    );

    final sumParticipantDiscounts = summary.participantShares.fold<int>(
      0,
      (sum, share) => sum + share.discountShare.cents,
    );
    expect(
      sumParticipantDiscounts + summary.unassignedDiscountShare.cents,
      summary.discountTotal.cents,
    );

    final sumParticipantTips = summary.participantShares.fold<int>(
      0,
      (sum, share) => sum + share.tipShare.cents,
    );
    expect(
      sumParticipantTips + summary.unassignedTipShare.cents,
      summary.tipTotal.cents,
    );

    for (final share in summary.participantShares) {
      final sumAllocations = share.allocations.fold<int>(
        0,
        (sum, alloc) => sum + alloc.amount.cents,
      );
      expect(sumAllocations, share.itemsSubtotal.cents);
      expect(
        share.itemsSubtotal + share.discountShare + share.tipShare,
        share.total,
      );
    }

    for (final detail in summary.itemDetails) {
      final sumItemParts = detail.amountByParticipantId.values.fold<int>(
        0,
        (sum, money) => sum + money.cents,
      );
      expect(
        sumItemParts + detail.unassignedAmount.cents,
        detail.item.totalPrice.cents,
      );
    }
  }

  group('ByItemSplitStrategy — Core scenarios', () {
    test('handles newly scanned bill with 0 participants as 100 % unassigned',
        () {
      final bill = Bill(
        id: 'b_1',
        createdAt: now,
        items: const [
          BillItem(id: 'i_1', name: 'Pulpo', totalPrice: Money.fromCents(1850)),
          BillItem(id: 'i_2', name: 'Pan', totalPrice: Money.fromCents(300)),
        ],
      );

      final result = strategy.calculate(bill);
      expect(result, isA<Success<BillSplitSummary, Failure>>());

      final summary = result.valueOrNull!;
      expectAccountingInvariants(summary);
      expect(summary.grandTotal, const Money.fromCents(2150));
      expect(summary.assignedTotal, const Money.zero());
      expect(summary.unassignedTotal, const Money.fromCents(2150));
      expect(summary.unassignedItemsCount, 2);
      expect(summary.isFullyAssigned, isFalse);
    });

    test('assigns individual dishes with zero unassigned balance', () {
      final bill = Bill(
        id: 'b_2',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Entrecot',
            totalPrice: Money.fromCents(1950),
          ),
          BillItem(
            id: 'i_2',
            name: 'Merluza',
            totalPrice: Money.fromCents(1600),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
          ItemClaim(itemId: 'i_2', participantId: 'p_2'),
        ],
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(summary.isFullyAssigned, isTrue);
      expect(
        summary.shareForParticipant('p_1')!.total,
        const Money.fromCents(1950),
      );
      expect(
        summary.shareForParticipant('p_2')!.total,
        const Money.fromCents(1600),
      );
    });

    test('splits a single shared dish of 10,00 € among 3 as 3,34 / 3,33 / 3,33',
        () {
      final bill = Bill(
        id: 'b_3',
        createdAt: now,
        participants: const [alice, bob, carlos],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Croquetas',
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
          ItemClaim(itemId: 'i_1', participantId: 'p_2'),
          ItemClaim(itemId: 'i_1', participantId: 'p_3'),
        ],
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(
        summary.participantShares.map((s) => s.total.cents).toList(),
        [334, 333, 333],
      );
      expect(summary.isFullyAssigned, isTrue);
    });

    test('rotates penny remainders fairly across 3 shared 10,00 € dishes', () {
      final bill = Bill(
        id: 'b_4',
        createdAt: now,
        participants: const [alice, bob, carlos],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Patatas',
            totalPrice: Money.fromCents(1000),
          ),
          BillItem(
            id: 'i_2',
            name: 'Croquetas',
            totalPrice: Money.fromCents(1000),
          ),
          BillItem(
            id: 'i_3',
            name: 'Calamares',
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
          ItemClaim(itemId: 'i_1', participantId: 'p_2'),
          ItemClaim(itemId: 'i_1', participantId: 'p_3'),
          ItemClaim(itemId: 'i_2', participantId: 'p_1'),
          ItemClaim(itemId: 'i_2', participantId: 'p_2'),
          ItemClaim(itemId: 'i_2', participantId: 'p_3'),
          ItemClaim(itemId: 'i_3', participantId: 'p_1'),
          ItemClaim(itemId: 'i_3', participantId: 'p_2'),
          ItemClaim(itemId: 'i_3', participantId: 'p_3'),
        ],
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      // Every diner pays exactly 10,00 € instead of 10,02 / 9,99 / 9,99.
      expect(
        summary.participantShares.map((s) => s.total.cents).toList(),
        [1000, 1000, 1000],
      );
    });

    test('supports unequal share weights on a shared item', () {
      final bill = Bill(
        id: 'b_5',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Jarra de sangría',
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1', shares: 2),
          ItemClaim(itemId: 'i_1', participantId: 'p_2'),
        ],
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(
        summary.shareForParticipant('p_1')!.total,
        const Money.fromCents(667),
      );
      expect(
        summary.shareForParticipant('p_2')!.total,
        const Money.fromCents(333),
      );
    });
  });

  group('ByItemSplitStrategy — Grouped quantities (perUnit)', () {
    test('tracks remaining unclaimed units in unassigned balance', () {
      final bill = Bill(
        id: 'b_6',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Caña Estrella',
            quantity: 4,
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1', shares: 2),
          ItemClaim(itemId: 'i_1', participantId: 'p_2'),
        ],
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(
        summary.shareForParticipant('p_1')!.total,
        const Money.fromCents(500),
      );
      expect(
        summary.shareForParticipant('p_2')!.total,
        const Money.fromCents(250),
      );
      expect(summary.unassignedTotal, const Money.fromCents(250));
      expect(summary.unassignedItemsCount, 1);
      expect(summary.itemDetails.single.remainingUnits, 1);
      expect(summary.isFullyAssigned, isFalse);
    });

    test('keeps exact cents on non-divisible bundle pricing (3x = 10,00 €)',
        () {
      final bill = Bill(
        id: 'b_7',
        createdAt: now,
        participants: const [alice, bob, carlos],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Tercio promoción 3x10€',
            quantity: 3,
            totalPrice: Money.fromCents(1000),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
          ItemClaim(itemId: 'i_1', participantId: 'p_2'),
        ],
      );

      final partialSummary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(partialSummary);
      expect(
        partialSummary.shareForParticipant('p_1')!.total,
        const Money.fromCents(334),
      );
      expect(
        partialSummary.shareForParticipant('p_2')!.total,
        const Money.fromCents(333),
      );
      expect(partialSummary.unassignedTotal, const Money.fromCents(333));

      final fullBill = bill.copyWith(
        claims: [
          ...bill.claims,
          const ItemClaim(itemId: 'i_1', participantId: 'p_3'),
        ],
      );
      final fullSummary = strategy.calculate(fullBill).valueOrNull!;
      expectAccountingInvariants(fullSummary);
      expect(fullSummary.isFullyAssigned, isTrue);
      expect(
        fullSummary.participantShares.map((s) => s.total.cents).toList(),
        [334, 333, 333],
      );
    });
  });

  group('ByItemSplitStrategy — Tips, discounts & edge cases', () {
    test('allocates percentage tip proportionally across assigned & unassigned',
        () {
      final bill = Bill(
        id: 'b_8',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(id: 'i_1', name: 'A', totalPrice: Money.fromCents(2000)),
          BillItem(id: 'i_2', name: 'B', totalPrice: Money.fromCents(1000)),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
        ],
        tip: const PercentageAdjustment.tipPercent(10),
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(summary.tipTotal, const Money.fromCents(300));
      expect(
        summary.shareForParticipant('p_1')!.tipShare,
        const Money.fromCents(200),
      );
      expect(
        summary.shareForParticipant('p_1')!.total,
        const Money.fromCents(2200),
      );
      // Bob claimed nothing -> 0,00 € tip and 0,00 € total.
      expect(summary.shareForParticipant('p_2')!.total, const Money.zero());
      expect(summary.unassignedItemsSubtotal, const Money.fromCents(1000));
      expect(summary.unassignedTipShare, const Money.fromCents(100));
      expect(summary.unassignedTotal, const Money.fromCents(1100));
    });

    test('applies combined discount and tip with tipAfterDiscount toggle', () {
      final baseBill = Bill(
        id: 'b_9',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(id: 'i_1', name: 'A', totalPrice: Money.fromCents(6000)),
          BillItem(id: 'i_2', name: 'B', totalPrice: Money.fromCents(4000)),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
          ItemClaim(itemId: 'i_2', participantId: 'p_2'),
        ],
        discount: const PercentageAdjustment.discountPercent(10),
        tip: const PercentageAdjustment.tipPercent(10),
      );

      // Default tipAfterDiscount: true -> 100€ - 10€ = 90€ -> tip 9€ -> 99€
      final afterDiscount = strategy.calculate(baseBill).valueOrNull!;
      expectAccountingInvariants(afterDiscount);
      expect(afterDiscount.discountTotal, const Money.fromCents(-1000));
      expect(afterDiscount.tipTotal, const Money.fromCents(900));
      expect(afterDiscount.grandTotal, const Money.fromCents(9900));
      expect(
        afterDiscount.shareForParticipant('p_1')!.total,
        const Money.fromCents(5940),
      );
      expect(
        afterDiscount.shareForParticipant('p_2')!.total,
        const Money.fromCents(3960),
      );

      // tipAfterDiscount: false -> tip on 100€ = 10€ -> total 100€
      final beforeDiscount = strategy
          .calculate(baseBill.copyWith(tipAfterDiscount: false))
          .valueOrNull!;
      expectAccountingInvariants(beforeDiscount);
      expect(beforeDiscount.tipTotal, const Money.fromCents(1000));
      expect(beforeDiscount.grandTotal, const Money.fromCents(10000));
    });

    test('handles 100 % discount combined with a fixed cash tip', () {
      final bill = Bill(
        id: 'b_10',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Menú A',
            totalPrice: Money.fromCents(1500),
          ),
          BillItem(
            id: 'i_2',
            name: 'Menú B',
            totalPrice: Money.fromCents(1500),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
          ItemClaim(itemId: 'i_2', participantId: 'p_2'),
        ],
        discount: const PercentageAdjustment.discountPercent(100),
        tip: const FixedAmountAdjustment.tip(amount: Money.fromCents(300)),
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(summary.grandTotal, const Money.fromCents(300));
      expect(
        summary.shareForParticipant('p_1')!.total,
        const Money.fromCents(150),
      );
      expect(
        summary.shareForParticipant('p_2')!.total,
        const Money.fromCents(150),
      );
    });

    test('handles 0,00 € free items without blocking balance or crashing', () {
      final bill = Bill(
        id: 'b_11',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(id: 'i_1', name: 'Agua jarra', totalPrice: Money.zero()),
        ],
        tip: const FixedAmountAdjustment.tip(amount: Money.fromCents(201)),
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(summary.unassignedItemsCount, 0);
      expect(summary.isFullyAssigned, isTrue);
      expect(
        summary.participantShares.map((s) => s.total.cents).toList(),
        [101, 100],
      );
    });

    test('reconciles a realistic Spanish dinner table across 6 diners', () {
      const diners = [
        Participant(id: 'p_1', name: 'Ana', colorIndex: 0, isHost: true),
        Participant(id: 'p_2', name: 'Brais', colorIndex: 1),
        Participant(id: 'p_3', name: 'Carmen', colorIndex: 2),
        Participant(id: 'p_4', name: 'Diego', colorIndex: 3),
        Participant(id: 'p_5', name: 'Elena', colorIndex: 4),
        Participant(id: 'p_6', name: 'Félix', colorIndex: 5),
      ];

      final bill = Bill(
        id: 'b_galicia',
        title: 'Pulpería A Coruña',
        createdAt: now,
        participants: diners,
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Pulpo á feira',
            totalPrice: Money.fromCents(1985),
          ),
          BillItem(
            id: 'i_2',
            name: 'Zamburiñas',
            totalPrice: Money.fromCents(1690),
          ),
          BillItem(
            id: 'i_3',
            name: 'Pimientos de Padrón',
            totalPrice: Money.fromCents(750),
          ),
          BillItem(
            id: 'i_4',
            name: 'Caña Estrella Galicia',
            quantity: 8,
            totalPrice: Money.fromCents(2080),
          ),
          BillItem(
            id: 'i_5',
            name: 'Botella Albariño',
            totalPrice: Money.fromCents(1850),
          ),
          BillItem(
            id: 'i_6',
            name: 'Tarta de Santiago',
            totalPrice: Money.fromCents(550),
          ),
        ],
        claims: const [
          // Pulpo shared by all 6
          ItemClaim(itemId: 'i_1', participantId: 'p_1'),
          ItemClaim(itemId: 'i_1', participantId: 'p_2'),
          ItemClaim(itemId: 'i_1', participantId: 'p_3'),
          ItemClaim(itemId: 'i_1', participantId: 'p_4'),
          ItemClaim(itemId: 'i_1', participantId: 'p_5'),
          ItemClaim(itemId: 'i_1', participantId: 'p_6'),
          // Zamburiñas shared by 5 (Elena allergic)
          ItemClaim(itemId: 'i_2', participantId: 'p_1'),
          ItemClaim(itemId: 'i_2', participantId: 'p_2'),
          ItemClaim(itemId: 'i_2', participantId: 'p_3'),
          ItemClaim(itemId: 'i_2', participantId: 'p_4'),
          ItemClaim(itemId: 'i_2', participantId: 'p_6'),
          // Pimientos shared by all 6
          ItemClaim(itemId: 'i_3', participantId: 'p_1'),
          ItemClaim(itemId: 'i_3', participantId: 'p_2'),
          ItemClaim(itemId: 'i_3', participantId: 'p_3'),
          ItemClaim(itemId: 'i_3', participantId: 'p_4'),
          ItemClaim(itemId: 'i_3', participantId: 'p_5'),
          ItemClaim(itemId: 'i_3', participantId: 'p_6'),
          // 8 cañas per unit: 2 + 2 + 1 + 2 + 0 + 1 = 8
          ItemClaim(itemId: 'i_4', participantId: 'p_1', shares: 2),
          ItemClaim(itemId: 'i_4', participantId: 'p_2', shares: 2),
          ItemClaim(itemId: 'i_4', participantId: 'p_3'),
          ItemClaim(itemId: 'i_4', participantId: 'p_4', shares: 2),
          ItemClaim(itemId: 'i_4', participantId: 'p_6'),
          // Albariño shared by 3 (weighted 1, 2, 1)
          ItemClaim(itemId: 'i_5', participantId: 'p_3'),
          ItemClaim(itemId: 'i_5', participantId: 'p_5', shares: 2),
          ItemClaim(itemId: 'i_5', participantId: 'p_6'),
          // Tarta solo Elena
          ItemClaim(itemId: 'i_6', participantId: 'p_5'),
        ],
        discount: const FixedAmountAdjustment.discount(
          amount: Money.fromCents(500),
        ),
        tip: const PercentageAdjustment.tip(basisPoints: 750), // 7.5 %
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expectAccountingInvariants(summary);
      expect(summary.isFullyAssigned, isTrue);
      expect(summary.itemsSubtotal, const Money.fromCents(8905));
      expect(summary.discountTotal, const Money.fromCents(-500));
      // 7.5 % of (8905 - 500 = 8405) = 630.375 -> 630 cents
      expect(summary.tipTotal, const Money.fromCents(630));
      expect(summary.grandTotal, const Money.fromCents(9035));
    });

    test('maintains exact cent invariants across 1..15 diners and prime prices',
        () {
      const primePrices = [1, 7, 13, 100, 333, 999, 1000, 3333];
      for (var n = 1; n <= 15; n++) {
        final participants = List<Participant>.generate(
          n,
          (i) => Participant(id: 'p_$i', name: 'Diner $i', colorIndex: i),
        );
        final items = [
          for (var k = 0; k < primePrices.length; k++)
            BillItem(
              id: 'i_$k',
              name: 'Item $k',
              totalPrice: Money.fromCents(primePrices[k]),
            ),
        ];
        final claims = [
          for (final item in items)
            for (final p in participants)
              ItemClaim(itemId: item.id, participantId: p.id),
        ];

        final bill = Bill(
          id: 'stress_$n',
          createdAt: now,
          participants: participants,
          items: items,
          claims: claims,
          discount: const PercentageAdjustment.discount(basisPoints: 1250),
          tip: const PercentageAdjustment.tip(basisPoints: 875),
        );

        final summary = strategy.calculate(bill).valueOrNull!;
        expectAccountingInvariants(summary);
        expect(summary.isFullyAssigned, isTrue);

        // Fair rounding rotation keeps item subtotals within 1 cent across
        // all N diners (instead of drifting up to items.length cents), and
        // combined subtotal + proportional discount + tip within <= 2 cents.
        final itemSubtotals =
            summary.participantShares.map((s) => s.itemsSubtotal.cents);
        final minSub = itemSubtotals.reduce((a, b) => a < b ? a : b);
        final maxSub = itemSubtotals.reduce((a, b) => a > b ? a : b);
        expect(maxSub - minSub, lessThanOrEqualTo(1));

        final totals = summary.participantShares.map((s) => s.total.cents);
        final minCents = totals.reduce((a, b) => a < b ? a : b);
        final maxCents = totals.reduce((a, b) => a > b ? a : b);
        expect(maxCents - minCents, lessThanOrEqualTo(2));
      }
    });
  });

  group('ByItemSplitStrategy — Validation failures (never throws)', () {
    test('rejects discount larger than items subtotal', () {
      final bill = Bill(
        id: 'err_1',
        createdAt: now,
        items: const [
          BillItem(id: 'i_1', name: 'Café', totalPrice: Money.fromCents(200)),
        ],
        discount: const FixedAmountAdjustment.discount(
          amount: Money.fromCents(300),
        ),
      );

      final result = strategy.calculate(bill);
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull, isA<ValidationFailure>());
      expect(result.failureOrNull!.code, 'discount_exceeds_subtotal');
    });

    test('rejects perUnit claims exceeding item quantity', () {
      final bill = Bill(
        id: 'err_2',
        createdAt: now,
        participants: const [alice, bob],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Cañas',
            quantity: 3,
            totalPrice: Money.fromCents(750),
          ),
        ],
        claims: const [
          ItemClaim(itemId: 'i_1', participantId: 'p_1', shares: 2),
          ItemClaim(itemId: 'i_1', participantId: 'p_2', shares: 2),
        ],
      );

      final result = strategy.calculate(bill);
      expect(result.failureOrNull?.code, 'exceeds_item_quantity');
    });

    test('rejects currency mismatch, negative price, and invalid percentage',
        () {
      final currencyBill = Bill(
        id: 'err_3',
        createdAt: now,
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Burger',
            totalPrice: Money.fromCents(1000, currencyCode: 'USD'),
          ),
        ],
      );
      expect(
        strategy.calculate(currencyBill).failureOrNull?.code,
        'currency_mismatch',
      );

      final negativeItemBill = Bill(
        id: 'err_4',
        createdAt: now,
        items: const [
          BillItem(id: 'i_1', name: 'Neg', totalPrice: Money.fromCents(-100)),
        ],
      );
      expect(
        strategy.calculate(negativeItemBill).failureOrNull?.code,
        'negative_item_price',
      );

      final badDiscountPctBill = Bill(
        id: 'err_5',
        createdAt: now,
        items: const [
          BillItem(id: 'i_1', name: 'Ok', totalPrice: Money.fromCents(1000)),
        ],
        discount: const PercentageAdjustment.discountPercent(120),
      );
      expect(
        strategy.calculate(badDiscountPctBill).failureOrNull?.code,
        'invalid_discount_percentage',
      );

      final wrongKindBill = Bill(
        id: 'err_6',
        createdAt: now,
        tip: const PercentageAdjustment.discountPercent(10),
      );
      expect(
        strategy.calculate(wrongKindBill).failureOrNull?.code,
        'invalid_tip_kind',
      );
    });
  });
}
