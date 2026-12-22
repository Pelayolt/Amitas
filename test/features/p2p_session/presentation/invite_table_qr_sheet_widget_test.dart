import 'dart:async';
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
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:amitas/features/p2p_session/domain/usecases/decode_guest_invite_link_use_case.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

final class _DelayedStartP2pHostRepo implements P2pHostSessionRepository {
  GuestInviteLink? startedWithLink;
  final _controller = StreamController<P2pHostSessionSnapshot>.broadcast();

  @override
  Stream<P2pHostSessionSnapshot> get snapshots => _controller.stream;

  @override
  Future<Result<P2pHostSessionSnapshot, Failure>> startHosting({
    required GuestInviteLink inviteLink,
    required Bill initialBill,
  }) async {
    startedWithLink = inviteLink;
    // Simulate async Nostr relay handshake delay.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final snapshot = P2pHostSessionSnapshot(
      inviteLink: inviteLink,
      bill: initialBill,
      connectedPublicIds: const {},
      connectedRelayCount: 4,
    );
    _controller.add(snapshot);
    return Success(snapshot);
  }

  @override
  Future<Result<void, Failure>> syncHostBill(Bill updatedBill) async =>
      const Success(null);

  @override
  Future<Result<void, Failure>> resumeHosting() async => const Success(null);

  @override
  Future<void> stopHosting() async {}
}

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
  late _DelayedStartP2pHostRepo hostRepo;

  setUp(() async {
    shareRepo = _FakeShareRepository();
    hostRepo = _DelayedStartP2pHostRepo();
    await configureDependencies(
      useFakeOcr: true,
      shareRepositoryOverride: shareRepo,
      p2pHostSessionRepositoryOverride: hostRepo,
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

    // Regression check: QR/shared link MUST have the exact same roomId &
    // secretKey as the Host session even while relays are connecting async!
    await tester.pump(const Duration(milliseconds: 300));
    expect(hostRepo.startedWithLink, isNotNull);
    expect(decoded.roomId, hostRepo.startedWithLink!.roomId);
    expect(decoded.secretKey, hostRepo.startedWithLink!.secretKey);

    // Embedded P2P management lives cleanly inside the QR modal, and the old
    // green banner ("Ver QR" / "relays") is completely gone from BillTablePage.
    expect(find.textContaining('Mesa en directo'), findsOneWidget);
    expect(find.text('Ver QR'), findsNothing);
    expect(find.textContaining('relays'), findsNothing);

    // Tapping "Cerrar mesa colaborativa" closes the modal and immediately
    // flips the AppBar QR indicator back to inactive (red).
    await tester.tap(find.byTooltip('Cerrar mesa colaborativa'));
    await tester.pumpAndSettle();

    expect(find.text('Invitar a la mesa'), findsNothing);
    expect(
      find.byTooltip('Mesa P2P inactiva · Toca para abrir QR e invitar'),
      findsOneWidget,
    );
    expect(
      find.text('Mesa colaborativa cerrada · Sigues en modo offline.'),
      findsOneWidget,
    );

    // Reopening QR for the exact same bill reuses the identical room & key.
    await tester.tap(find.byIcon(Icons.qr_code_2_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mesa en directo'), findsOneWidget);
    await tester.tap(find.text('Compartir enlace (WhatsApp)'));
    await tester.pumpAndSettle();

    final secondUrlMatch =
        RegExp(r'https://[^\s]+').firstMatch(shareRepo.lastText!);
    expect(secondUrlMatch, isNotNull);
    final decodedAgain = sl<DecodeGuestInviteLinkUseCase>()(
      secondUrlMatch!.group(0)!,
    ).valueOrNull!;
    expect(decodedAgain.roomId, decoded.roomId);
    expect(decodedAgain.secretKey, decoded.secretKey);
  });
}
