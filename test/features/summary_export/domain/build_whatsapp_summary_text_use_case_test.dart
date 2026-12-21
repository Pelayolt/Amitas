import 'dart:typed_data';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/by_item_split_strategy.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:amitas/features/summary_export/domain/usecases/build_whatsapp_summary_text_use_case.dart';
import 'package:amitas/features/summary_export/domain/usecases/export_summary_use_case.dart';
import 'package:test/test.dart';

final class _FakeShareRepository implements ShareRepository {
  String? lastSharedText;
  String? lastSharedSubject;
  String? lastFileName;
  Uint8List? lastPngBytes;

  @override
  Future<Result<void, Failure>> shareText({
    required String text,
    String? subject,
  }) async {
    lastSharedText = text;
    lastSharedSubject = subject;
    return const Success(null);
  }

  @override
  Future<Result<void, Failure>> sharePngBytes({
    required Uint8List pngBytes,
    required String fileName,
    String? text,
    String? subject,
  }) async {
    lastPngBytes = pngBytes;
    lastFileName = fileName;
    lastSharedText = text;
    lastSharedSubject = subject;
    return const Success(null);
  }
}

void main() {
  const buildText = BuildWhatsAppSummaryTextUseCase();
  const strategy = ByItemSplitStrategy();
  final now = DateTime.utc(2026, 12, 21, 16);

  test('formats balanced WhatsApp summary with fractions, discount, and tip',
      () {
    final bill = Bill(
      id: 'exp_1',
      title: 'Pulpería O Faro',
      createdAt: now,
      participants: const [
        Participant(id: 'p_1', name: 'Ana', colorIndex: 0, isHost: true),
        Participant(id: 'p_2', name: 'Brais', colorIndex: 1),
      ],
      items: const [
        BillItem(
          id: 'i_1',
          name: 'Pulpo á feira',
          totalPrice: Money.fromCents(2000),
        ),
        BillItem(
          id: 'i_2',
          name: 'Caña Estrella',
          quantity: 2,
          totalPrice: Money.fromCents(500),
        ),
      ],
      claims: const [
        ItemClaim(itemId: 'i_1', participantId: 'p_1'),
        ItemClaim(itemId: 'i_1', participantId: 'p_2'),
        ItemClaim(itemId: 'i_2', participantId: 'p_1', shares: 2),
      ],
      discount: const FixedAmountAdjustment.discount(
        amount: Money.fromCents(500),
      ),
      tip: const PercentageAdjustment.tipPercent(10),
    );

    final summary = strategy.calculate(bill).valueOrNull!;
    final text = buildText(bill: bill, summary: summary).valueOrNull!;

    expect(text, contains('*Pulpería O Faro*'));
    expect(text, contains('Pulpo á feira (1/2)'));
    expect(text, contains('Descuento: -5,00 €'));
    expect(text, contains('Propina: +2,00 €'));
    expect(text, contains('*TOTAL CUENTA: 22,00 €*'));
    expect(text, isNot(contains('Faltan')));
    expect(text, contains('Dividido al céntimo con *A Mitas*'));
  });

  test('includes unassigned warning when bill is not yet fully assigned', () {
    final bill = Bill(
      id: 'exp_2',
      title: 'Bar Central',
      createdAt: now,
      items: const [
        BillItem(id: 'i_1', name: 'Tortilla', totalPrice: Money.fromCents(800)),
      ],
    );

    final summary = strategy.calculate(bill).valueOrNull!;
    final text = buildText(bill: bill, summary: summary).valueOrNull!;

    expect(text, contains('Faltan 8,00 € por asignar (1 art.)'));
  });

  test('ExportSummaryUseCase sanitizes PNG filename and rejects empty bytes',
      () async {
    final shareRepo = _FakeShareRepository();
    final useCase = ExportSummaryUseCase(shareRepository: shareRepo);
    final bill = Bill(
      id: 'exp_3',
      title: 'Pulpería O Faro!!',
      createdAt: now,
      items: const [
        BillItem(id: 'i_1', name: 'Pan', totalPrice: Money.fromCents(200)),
      ],
    );
    final summary = strategy.calculate(bill).valueOrNull!;

    final emptyResult = await useCase.shareAsPng(
      pngBytes: Uint8List(0),
      bill: bill,
      summary: summary,
    );
    expect(emptyResult.failureOrNull, isA<ExportFailure>());

    final pngResult = await useCase.shareAsPng(
      pngBytes: Uint8List.fromList([137, 80, 78, 71]),
      bill: bill,
      summary: summary,
    );
    expect(pngResult.isSuccess, isTrue);
    expect(shareRepo.lastFileName, 'a_mitas_pulper_a_o_faro.png');
    expect(shareRepo.lastPngBytes, hasLength(4));

    final textResult = await useCase.shareAsText(bill: bill, summary: summary);
    expect(textResult.isSuccess, isTrue);
    expect(shareRepo.lastSharedText, contains('*Pulpería O Faro!!*'));
  });
}
