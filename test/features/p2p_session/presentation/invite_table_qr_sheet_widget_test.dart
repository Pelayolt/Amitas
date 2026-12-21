import 'dart:typed_data';

import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/pages/bill_table_page.dart';
import 'package:amitas/features/p2p_session/domain/usecases/decode_guest_invite_link_use_case.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

final class _FakeShareRepository implements ShareRepository {
  String? lastText;

  @override
  Future<Result<void, Failure>> shareText({
    required String text,
    String? subject,
  }) async {
    lastText = text;
    return const Success(null);
  }

  @override
  Future<Result<void, Failure>> sharePngBytes({
    required Uint8List pngBytes,
    required String fileName,
    String? text,
    String? subject,
  }) async {
    return const Success(null);
  }
}

void main() {
  late _FakeShareRepository shareRepo;

  setUp(() async {
    shareRepo = _FakeShareRepository();
    await configureDependencies(
      useFakeOcr: true,
      shareRepositoryOverride: shareRepo,
    );
  });

  tearDown(() async {
    await sl.reset();
  });

  testWidgets(
      'opens QR sheet from BillTablePage and shares valid stateless URL',
      (tester) async {
    final bill = Bill(
      id: 'qr_widget_bill',
      title: 'Pulpería O Faro',
      createdAt: DateTime.utc(2026, 12, 21, 16, 30),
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

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: BlocProvider<BillSplitterCubit>(
          create: (_) => sl<BillSplitterCubit>()..loadBill(bill),
          child: const BillTablePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the QR icon in BillTablePage AppBar.
    await tester.tap(find.byIcon(Icons.qr_code_2_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Invitar a la mesa'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);

    // Share invite link and verify decoded payload matches the bill.
    await tester.tap(find.text('Compartir enlace (WhatsApp)'));
    await tester.pumpAndSettle();

    expect(shareRepo.lastText, isNotNull);
    final urlMatch =
        RegExp(r'https://[^\s]+').firstMatch(shareRepo.lastText!);
    expect(urlMatch, isNotNull);

    final decoded =
        sl<DecodeGuestInviteLinkUseCase>()(urlMatch!.group(0)!).valueOrNull!;
    expect(decoded.payload.title, 'Pulpería O Faro');
    expect(decoded.payload.items, hasLength(2));
    expect(decoded.payload.items[1].quantity, 4);
  });
}
