import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/equal_split_strategy.dart';
import 'package:test/test.dart';

void main() {
  const strategy = EqualSplitStrategy();
  final now = DateTime.utc(2026, 12, 21, 15, 30);

  const alice = Participant(id: 'p_1', name: 'Alice', colorIndex: 0);
  const bob = Participant(id: 'p_2', name: 'Bob', colorIndex: 1);
  const carlos = Participant(id: 'p_3', name: 'Carlos', colorIndex: 2);

  group('EqualSplitStrategy', () {
    test('splits 10,00 € among 3 as [334, 333, 333]', () {
      final bill = Bill(
        id: 'eq_1',
        createdAt: now,
        participants: const [alice, bob, carlos],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Menú',
            totalPrice: Money.fromCents(1000),
          ),
        ],
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expect(summary.isFullyAssigned, isTrue);
      expect(summary.unassignedTotal, const Money.zero());
      expect(
        summary.participantShares.map((s) => s.total.cents).toList(),
        [334, 333, 333],
      );
    });

    test('keeps spread <= 1 cent when combining subtotal, discount, and tip',
        () {
      // 10,00 € subtotal + 1,00 € tip = 11,00 € among 3 -> [367, 367, 366]
      // instead of naive [368, 366, 366].
      final bill = Bill(
        id: 'eq_2',
        createdAt: now,
        participants: const [alice, bob, carlos],
        items: const [
          BillItem(
            id: 'i_1',
            name: 'Plato',
            totalPrice: Money.fromCents(1000),
          ),
        ],
        tip: const FixedAmountAdjustment.tip(amount: Money.fromCents(100)),
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expect(
        summary.participantShares.map((s) => s.total.cents).toList(),
        [367, 367, 366],
      );
      expect(summary.assignedTotal, const Money.fromCents(1100));
    });

    test('guarantees max - min <= 1 cent across prime items, discount, and tip',
        () {
      for (var n = 1; n <= 12; n++) {
        final participants = List<Participant>.generate(
          n,
          (i) => Participant(id: 'p_$i', name: 'P$i', colorIndex: i),
        );
        final bill = Bill(
          id: 'eq_stress_$n',
          createdAt: now,
          participants: participants,
          items: const [
            BillItem(id: 'i_1', name: 'A', totalPrice: Money.fromCents(1001)),
            BillItem(id: 'i_2', name: 'B', totalPrice: Money.fromCents(733)),
            BillItem(id: 'i_3', name: 'C', totalPrice: Money.fromCents(199)),
            BillItem(id: 'i_4', name: 'D', totalPrice: Money.fromCents(17)),
          ],
          discount: const FixedAmountAdjustment.discount(
            amount: Money.fromCents(205),
          ),
          tip: const PercentageAdjustment.tip(basisPoints: 1000),
        );

        final summary = strategy.calculate(bill).valueOrNull!;
        final totals = summary.participantShares.map((s) => s.total.cents);
        final minCents = totals.reduce((a, b) => a < b ? a : b);
        final maxCents = totals.reduce((a, b) => a > b ? a : b);

        expect(maxCents - minCents, lessThanOrEqualTo(1));
        expect(
          totals.fold<int>(0, (sum, c) => sum + c),
          summary.grandTotal.cents,
        );
        expect(summary.isFullyAssigned, isTrue);
      }
    });

    test('reports 100 % unassigned gracefully when 0 participants exist', () {
      final bill = Bill(
        id: 'eq_empty',
        createdAt: now,
        items: const [
          BillItem(id: 'i_1', name: 'Café', totalPrice: Money.fromCents(250)),
        ],
      );

      final summary = strategy.calculate(bill).valueOrNull!;
      expect(summary.participantShares, isEmpty);
      expect(summary.assignedTotal, const Money.zero());
      expect(summary.unassignedTotal, const Money.fromCents(250));
      expect(summary.unassignedItemsCount, 1);
      expect(summary.isFullyAssigned, isFalse);
    });
  });
}
