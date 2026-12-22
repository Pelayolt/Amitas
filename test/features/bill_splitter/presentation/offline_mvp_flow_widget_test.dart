import 'dart:typed_data';

import 'package:amitas/app.dart';
import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _InMemoryHistoryRepository implements BillHistoryRepository {
  final Map<String, (Bill, Money)> _store = {};

  @override
  Future<Result<void, Failure>> saveBill(
    Bill bill, {
    required Money grandTotal,
  }) async {
    _store[bill.id] = (bill, grandTotal);
    return const Success(null);
  }

  @override
  Future<Result<List<SavedBillEntry>, Failure>> getHistory() async {
    final entries = _store.values
        .map(
          (pair) => SavedBillEntry(
            id: pair.$1.id,
            title: pair.$1.title,
            createdAt: pair.$1.createdAt,
            grandTotal: pair.$2,
            participantCount: pair.$1.participants.length,
            itemCount: pair.$1.items.length,
            isLocked: pair.$1.isLocked,
          ),
        )
        .toList();
    return Success(entries);
  }

  @override
  Future<Result<Bill?, Failure>> loadBillById(String billId) async {
    return Success(_store[billId]?.$1);
  }

  @override
  Future<Result<void, Failure>> deleteBill(String billId) async {
    _store.remove(billId);
    return const Success(null);
  }
}

final class _RecordingShareRepository implements ShareRepository {
  String? sharedText;
  Uint8List? sharedPng;

  @override
  Future<Result<void, Failure>> shareText({
    required String text,
    String? subject,
  }) async {
    sharedText = text;
    return const Success(null);
  }

  @override
  Future<Result<void, Failure>> sharePngBytes({
    required Uint8List pngBytes,
    required String fileName,
    String? text,
    String? subject,
  }) async {
    sharedPng = pngBytes;
    return const Success(null);
  }
}

void main() {
  late _InMemoryHistoryRepository historyRepo;
  late _RecordingShareRepository shareRepo;

  setUp(() async {
    historyRepo = _InMemoryHistoryRepository();
    shareRepo = _RecordingShareRepository();
    await configureDependencies(
      useFakeOcr: true,
      historyRepositoryOverride: historyRepo,
      shareRepositoryOverride: shareRepo,
    );
  });

  tearDown(() async {
    await sl.reset();
  });

  testWidgets(
    'complete offline MVP flow: scan demo ticket -> edit -> tactile table '
    '-> balance -> export & save',
    (tester) async {
      await tester.pumpWidget(const AmitasApp());
      await tester.pumpAndSettle();

      // 0. First launch prompts once for the local host display name.
      expect(find.text('¿Cómo te llamas en la mesa?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Ana');
      await tester.tap(find.text('Empezar'));
      await tester.pumpAndSettle();

      // 1. Lands directly on clean receipt capture (no mode-choice modal,
      // no demo buttons, no verbose hero copy, top-right hamburger menu).
      expect(find.text('Foto al ticket y a repartir'), findsOneWidget);
      expect(find.text('PROBAR AL INSTANTE'), findsNothing);
      expect(find.text('Pulpería O Faro'), findsNothing);
      expect(find.text('100 % OFFLINE · AL CÉNTIMO'), findsNothing);
      expect(find.textContaining('Sin cuentas, sin nube'), findsNothing);
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);

      // Verify hamburger menu groups History & Theme while user avatar stays
      // visible in the top bar.
      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Historial offline'), findsOneWidget);
      expect(find.text('Modo noche'), findsOneWidget);
      // Dismiss popup menu.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // Verify advancing to "A mano" and pressing Back returns to main menu
      // instead of exiting the app.
      await tester.tap(find.text('A mano'));
      await tester.pumpAndSettle();
      expect(find.text('Repartir cuenta'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Foto al ticket y a repartir'), findsOneWidget);

      // 2. Scan realistic Galician pulpería ticket via main camera button.
      await tester.tap(find.text('Hacer foto al ticket'));
      await tester.pumpAndSettle();

      expect(find.text('PULPO A FEIRA'), findsOneWidget);
      expect(find.text('CAÑA ESTRELLA'), findsOneWidget);
      expect(find.text('39,60 €'), findsOneWidget);

      // 3. Proceed to tactile table screen — "Ana" is already auto-created!
      await tester.tap(find.text('Repartir cuenta'));
      await tester.pumpAndSettle();

      // Fixed reconciliation bar displays unassigned balance & item count.
      expect(
        find.text('Faltan 39,60 € por asignar (5 artículos)'),
        findsOneWidget,
      );
      expect(find.text('Ana'), findsOneWidget);

      // 4. Add a second diner (Brais) alongside auto-created host Ana.
      await tester.tap(find.text('Comensal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Brais');
      await tester.tap(find.text('Añadir'));
      await tester.pumpAndSettle();

      // 5. Distribute remaining items across the whole table in 1 tap.
      await tester.tap(find.text('Repartir resto'));
      await tester.pumpAndSettle();

      expect(
        find.text('Cuenta cuadrada · 0,00 € por asignar'),
        findsOneWidget,
      );

      // 6. Navigate to Summary & Export screen.
      await tester.tap(find.text('Resumen y compartir'));
      await tester.pumpAndSettle();

      expect(find.text('Dividido al céntimo con A Mitas'), findsOneWidget);
      expect(find.text('19,80 €'), findsNWidgets(2));

      // 7. Share WhatsApp text & save into local offline history.
      await tester.tap(find.text('Texto WhatsApp'));
      await tester.pumpAndSettle();
      expect(shareRepo.sharedText, contains('*PULPERIA O FARO*'));
      expect(shareRepo.sharedText, contains('19,80 €'));

      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      final saved = (await historyRepo.getHistory()).valueOrNull!;
      expect(saved, hasLength(1));
      expect(saved.single.grandTotal, const Money.fromCents(3960));
    },
  );

  testWidgets(
    'home screen has no infinite scroll and fits only visible recent bills '
    'with Ver todo opening full HistoryPage',
    (tester) async {
      // Seed 10 saved bills into local history.
      for (var i = 1; i <= 10; i++) {
        final bill = Bill(
          id: 'b_seed_$i',
          title: 'Mesón #$i',
          createdAt: DateTime.utc(2026, 12, 22, 20, i),
          items: const [
            BillItem(
              id: 'i_1',
              name: 'Tapa',
              totalPrice: Money.fromCents(500),
            ),
          ],
        );
        await historyRepo.saveBill(
          bill,
          grandTotal: const Money.fromCents(500),
        );
      }

      await tester.pumpWidget(const AmitasApp());
      await tester.pumpAndSettle();

      // Complete onboarding once.
      await tester.enterText(find.byType(TextField), 'Pelayo');
      await tester.tap(find.text('Empezar'));
      await tester.pumpAndSettle();

      // Home screen must NOT use a ListView (no infinite scroll).
      expect(find.byType(ListView), findsNothing);
      expect(find.text('CUENTAS RECIENTES'), findsOneWidget);
      expect(find.text('Ver todo'), findsOneWidget);

      // Only the rows that fit inside the available height are rendered
      // (fewer than all 10 on the 800x600 test viewport, with 0 overflow).
      expect(find.text('Mesón #1'), findsOneWidget);
      expect(find.text('Mesón #10'), findsNothing);

      // Tapping "Ver todo" opens full scrollable HistoryPage with all bills.
      await tester.tap(find.text('Ver todo'));
      await tester.pumpAndSettle();
      expect(find.text('Historial offline'), findsOneWidget);
      expect(find.byType(ListView), findsOneWidget);
    },
  );
}
