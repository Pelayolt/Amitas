import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/equal_split_strategy.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_state.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 21, 16);

  Bill buildSampleBill() {
    return Bill(
      id: 'cubit_bill',
      title: 'Pulpería',
      createdAt: now,
      items: const [
        BillItem(
          id: 'i_1',
          name: 'Pulpo',
          totalPrice: Money.fromCents(1800),
        ),
        BillItem(
          id: 'i_2',
          name: 'Caña',
          quantity: 2,
          totalPrice: Money.fromCents(500),
        ),
      ],
    );
  }

  group('BillSplitterCubit (UDF + BLoC/Cubit)', () {
    blocTest<BillSplitterCubit, BillSplitterState>(
      'adds diners, assigns shared & perUnit dishes with 1 thumb, and balances',
      build: BillSplitterCubit.new,
      act: (cubit) {
        cubit
          ..loadBill(buildSampleBill())
          ..addParticipant('Ana')
          ..tapItemForActiveParticipant('i_1') // Ana claims Pulpo
          ..tapItemForActiveParticipant('i_2') // Ana claims 1/2 Caña
          ..addParticipant('Brais')
          ..tapItemForActiveParticipant('i_1') // Brais shares Pulpo (1/2)
          ..tapItemForActiveParticipant('i_2'); // Brais claims 2nd Caña
      },
      verify: (cubit) {
        final state = cubit.state as BillSplitterActive;
        expect(state.summary.isFullyAssigned, isTrue);
        expect(state.summary.unassignedTotal, const Money.zero());
        expect(
          state.summary.shareForParticipant('p_1')!.total,
          const Money.fromCents(1150),
        );
        expect(
          state.summary.shareForParticipant('p_2')!.total,
          const Money.fromCents(1150),
        );
      },
    );

    blocTest<BillSplitterCubit, BillSplitterState>(
      'distributes orphan items and applies proportional tip & discount',
      build: BillSplitterCubit.new,
      act: (cubit) {
        cubit
          ..loadBill(buildSampleBill())
          ..addParticipant('Ana')
          ..addParticipant('Brais')
          ..distributeUnassignedItems()
          ..setTipPercent(10);
      },
      verify: (cubit) {
        final state = cubit.state as BillSplitterActive;
        expect(state.summary.isFullyAssigned, isTrue);
        // 23,00 € + 10 % (2,30 €) = 25,30 € -> 12,65 € each.
        expect(state.summary.grandTotal, const Money.fromCents(2530));
        expect(
          state.summary.shareForParticipant('p_1')!.total,
          const Money.fromCents(1265),
        );
        expect(
          state.summary.shareForParticipant('p_2')!.total,
          const Money.fromCents(1265),
        );
      },
    );

    blocTest<BillSplitterCubit, BillSplitterState>(
      'blocks claims and edits when host locks the bill',
      build: BillSplitterCubit.new,
      act: (cubit) {
        cubit
          ..loadBill(buildSampleBill())
          ..addParticipant('Ana')
          ..toggleLock()
          ..tapItemForActiveParticipant('i_1');
      },
      verify: (cubit) {
        final state = cubit.state as BillSplitterActive;
        expect(state.bill.isLocked, isTrue);
        expect(state.bill.claims, isEmpty);
        expect(state.transientError, const DomainFailure.billLocked());
      },
    );

    blocTest<BillSplitterCubit, BillSplitterState>(
      'switches cleanly to EqualSplitStrategy',
      build: BillSplitterCubit.new,
      act: (cubit) {
        cubit
          ..loadBill(buildSampleBill())
          ..addParticipant('Ana')
          ..addParticipant('Brais')
          ..addParticipant('Carlos')
          ..setStrategy(const EqualSplitStrategy());
      },
      verify: (cubit) {
        final state = cubit.state as BillSplitterActive;
        expect(state.strategy.id, 'equal');
        expect(state.summary.isFullyAssigned, isTrue);
        expect(
          state.summary.participantShares.map((s) => s.total.cents).toList(),
          [767, 767, 766],
        );
      },
    );
  });
}
