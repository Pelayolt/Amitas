import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/history/data/datasources/amitas_database.dart';
import 'package:amitas/features/history/data/repositories/drift_bill_history_repository.dart';
import 'package:amitas/features/history/domain/usecases/delete_bill_use_case.dart';
import 'package:amitas/features/history/domain/usecases/get_bill_history_use_case.dart';
import 'package:amitas/features/history/domain/usecases/load_bill_use_case.dart';
import 'package:amitas/features/history/domain/usecases/save_bill_use_case.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  late AmitasDatabase db;
  late DriftBillHistoryRepository repository;
  late SaveBillUseCase saveBill;
  late GetBillHistoryUseCase getHistory;
  late LoadBillUseCase loadBill;
  late DeleteBillUseCase deleteBill;

  setUp(() {
    db = AmitasDatabase(NativeDatabase.memory());
    repository = DriftBillHistoryRepository(database: db);
    saveBill = SaveBillUseCase(repository: repository);
    getHistory = GetBillHistoryUseCase(repository);
    loadBill = LoadBillUseCase(repository);
    deleteBill = DeleteBillUseCase(repository);
  });

  tearDown(() async {
    await db.close();
  });

  test('round-trips a full Bill aggregate through Drift SQLite losslessly',
      () async {
    final original = Bill(
      id: 'bill_sqlite_1',
      title: 'Pulpería O Faro',
      createdAt: DateTime.utc(2026, 12, 21, 14, 30),
      participants: const [
        Participant(id: 'p_1', name: 'Ana', colorIndex: 0, isHost: true),
        Participant(id: 'p_2', name: 'Brais', colorIndex: 1),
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
      claims: const [
        ItemClaim(itemId: 'i_1', participantId: 'p_1'),
        ItemClaim(itemId: 'i_1', participantId: 'p_2'),
        ItemClaim(itemId: 'i_2', participantId: 'p_1', shares: 2),
        ItemClaim(itemId: 'i_2', participantId: 'p_2', shares: 2),
      ],
      discount: const FixedAmountAdjustment.discount(
        amount: Money.fromCents(250),
      ),
      tip: const PercentageAdjustment.tipPercent(10),
      tipAfterDiscount: false,
      isLocked: true,
      receiptReportedTotal: const Money.fromCents(2700),
    );

    final saveResult = await saveBill(original);
    expect(saveResult.isSuccess, isTrue);

    final history = (await getHistory()).valueOrNull!;
    expect(history, hasLength(1));
    expect(history.single.id, 'bill_sqlite_1');
    expect(history.single.title, 'Pulpería O Faro');
    // 29,50 - 2,50 + (10 % of 29,50 = 2,95) = 29,95 €
    expect(history.single.grandTotal, const Money.fromCents(2995));
    expect(history.single.participantCount, 2);
    expect(history.single.itemCount, 2);
    expect(history.single.isLocked, isTrue);

    final loaded = (await loadBill('bill_sqlite_1')).valueOrNull!;
    expect(loaded, equals(original));
  });

  test('orders history newest-first, upserts updates, and deletes cleanly',
      () async {
    final older = Bill(
      id: 'b_old',
      title: 'Café Mañana',
      createdAt: DateTime.utc(2026, 12, 20, 9),
      items: const [
        BillItem(id: 'i_1', name: 'Café', totalPrice: Money.fromCents(180)),
      ],
    );
    final newer = Bill(
      id: 'b_new',
      title: 'Cena Noche',
      createdAt: DateTime.utc(2026, 12, 21, 21),
      items: const [
        BillItem(id: 'i_1', name: 'Pizza', totalPrice: Money.fromCents(1400)),
      ],
    );

    await saveBill(older);
    await saveBill(newer);

    final entries = (await getHistory()).valueOrNull!;
    expect(entries.map((e) => e.id).toList(), ['b_new', 'b_old']);

    // Upsert update on existing ID
    await saveBill(newer.copyWith(title: 'Cena Noche Actualizada'));
    final updated = (await loadBill('b_new')).valueOrNull!;
    expect(updated.title, 'Cena Noche Actualizada');

    // Delete & verify missing returns StorageFailure
    await deleteBill('b_old');
    final afterDelete = (await getHistory()).valueOrNull!;
    expect(afterDelete.map((e) => e.id).toList(), ['b_new']);

    final missingResult = await loadBill('b_old');
    expect(
      missingResult.failureOrNull,
      isA<StorageFailure>().having((f) => f.code, 'code', 'bill_not_found'),
    );
  });
}
