import 'dart:async';
import 'dart:io';

import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/core/theme/theme_mode_cubit.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/pages/bill_table_page.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/history/presentation/cubit/history_state.dart';
import 'package:amitas/features/history/presentation/pages/history_page.dart';
import 'package:amitas/features/receipt_scanner/data/datasources/receipt_image_picker.dart';
import 'package:amitas/features/receipt_scanner/presentation/cubit/receipt_scanner_cubit.dart';
import 'package:amitas/features/receipt_scanner/presentation/cubit/receipt_scanner_state.dart';
import 'package:amitas/features/receipt_scanner/presentation/widgets/item_editor_sheet.dart';
import 'package:amitas/features/user_profile/presentation/cubit/user_profile_cubit.dart';
import 'package:amitas/features/user_profile/presentation/cubit/user_profile_state.dart';
import 'package:amitas/features/user_profile/presentation/widgets/user_profile_setup.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// App landing screen implementing the instant offline-first flow with the
/// **«Café & Crema»** visual identity:
/// Branded Bento Hero -> Editable Receipt Review -> Tactile Table.
class ReceiptCapturePage extends StatelessWidget {
  /// Creates a [ReceiptCapturePage].
  const ReceiptCapturePage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;

    return BlocBuilder<ReceiptScannerCubit, ReceiptScannerState>(
      builder: (context, state) {
        final isHome = state is ReceiptScannerInitial;

        return PopScope(
          canPop: isHome,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !isHome) {
              context.read<ReceiptScannerCubit>().reset();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              titleSpacing: isHome ? 16 : 4,
              leading: isHome
                  ? null
                  : IconButton(
                      tooltip: 'Volver al inicio',
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        context.read<ReceiptScannerCubit>().reset();
                      },
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
              title: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AmitasMark(),
                  SizedBox(width: 10),
                  Text('A Mitas'),
                ],
              ),
              actions: [
                BlocBuilder<UserProfileCubit, UserProfileState>(
                  builder: (context, profileState) {
                    if (profileState is! UserProfileReady) {
                      return const SizedBox.shrink();
                    }
                    final profile = profileState.profile;
                    final avatarColor =
                        AppTheme.avatarColorFor(profile.colorIndex);
                    return Tooltip(
                      message: 'Tu perfil (${profile.name})',
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          showEditUserProfileSheet(
                            context,
                            currentProfile: profile,
                          );
                        },
                        child: Container(
                          width: 38,
                          height: 38,
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: avatarColor, width: 1.8),
                          ),
                          child: CircleAvatar(
                            backgroundColor: avatarColor,
                            child: Text(
                              profile.initials,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                _HomeHamburgerMenu(scannerState: state),
                const SizedBox(width: 12),
              ],
            ),
            body: SafeArea(
              child: switch (state) {
                ReceiptScannerInitial() => const _InitialCaptureView(),
                ReceiptScannerScanning(:final statusMessage) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const AmitasMark(size: 64),
                          const SizedBox(height: 22),
                          SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.8,
                              color: colors.vermut,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            statusMessage,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ReceiptScannerError(:final failure) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              CircleAvatar(
                                radius: 28,
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .errorContainer,
                                child: Icon(
                                  Icons.error_outline_rounded,
                                  size: 30,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                failure.message,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: () =>
                                    context.read<ReceiptScannerCubit>().reset(),
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Volver a intentar'),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: () => context
                                    .read<ReceiptScannerCubit>()
                                    .startManualReceipt(),
                                icon: const Icon(Icons.edit_note_rounded),
                                label: const Text('Introducir platos a mano'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ReceiptScannerLoaded() => _EditableReceiptView(state: state),
              },
            ),
          ),
        );
      },
    );
  }
}

class _HomeHamburgerMenu extends StatelessWidget {
  const _HomeHamburgerMenu({required this.scannerState});

  final ReceiptScannerState scannerState;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeCubit = context.read<ThemeModeCubit?>();
    final loaded = scannerState is ReceiptScannerLoaded
        ? scannerState as ReceiptScannerLoaded
        : null;
    final hasReceiptPhoto = loaded?.sourceImagePath != null &&
        File(loaded!.sourceImagePath!).existsSync();

    return PopupMenuButton<String>(
      tooltip: 'Menú',
      offset: const Offset(0, 46),
      color: colors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.hairline),
      ),
      onSelected: (value) async {
        unawaited(HapticFeedback.lightImpact());
        switch (value) {
          case 'photo':
            if (loaded?.sourceImagePath != null) {
              _showReceiptPhotoDialog(context, loaded!.sourceImagePath!);
            }
          case 'rescan':
            context.read<ReceiptScannerCubit>().reset();
          case 'history':
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const HistoryPage(),
              ),
            );
            if (context.mounted) {
              unawaited(context.read<HistoryCubit>().loadHistory());
            }
          case 'theme':
            themeCubit?.toggle(Theme.of(context).brightness);
        }
      },
      itemBuilder: (_) => [
        if (hasReceiptPhoto)
          PopupMenuItem<String>(
            value: 'photo',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.image_search_rounded, size: 19, color: colors.ink),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Ver foto del ticket',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (loaded != null)
          PopupMenuItem<String>(
            value: 'rescan',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.document_scanner_outlined,
                  size: 19,
                  color: colors.ink,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Escanear otro ticket',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (loaded != null) const PopupMenuDivider(height: 8),
        PopupMenuItem<String>(
          value: 'history',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.history_rounded, size: 19, color: colors.ink),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Historial offline',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (themeCubit != null)
          PopupMenuItem<String>(
            value: 'theme',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isDark ? Icons.wb_sunny_rounded : Icons.nightlight_round,
                  size: 19,
                  color: colors.ink,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    isDark ? 'Modo día' : 'Modo noche',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: colors.inset,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.menu_rounded,
          size: 20,
          color: colors.ink,
        ),
      ),
    );
  }
}

class _InitialCaptureView extends StatelessWidget {
  const _InitialCaptureView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.amitasColors;
    final cubit = context.read<ReceiptScannerCubit>();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean Hero Bento Card with viewfinder corners
          Container(
            decoration: BoxDecoration(
              color: colors.heroSurface,
              borderRadius: BorderRadius.circular(28),
              border: Theme.of(context).brightness == Brightness.dark
                  ? Border.all(color: colors.hairline)
                  : null,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(32),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: CustomPaint(
              painter: ViewfinderCornerPainter(
                color: colors.heroOnSurface.withAlpha(55),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Foto al ticket y a repartir',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: colors.heroOnSurface,
                        fontWeight: FontWeight.w800,
                        fontSize: 25,
                        height: 1.15,
                        letterSpacing: -0.7,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Material(
                      color: colors.accentOnDark,
                      borderRadius: BorderRadius.circular(22),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          cubit.scanFromOrigin(ReceiptImageOrigin.camera);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 16,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: colors.onAccentOnDark.withAlpha(24),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.camera_alt_rounded,
                                  size: 20,
                                  color: colors.onAccentOnDark,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Hacer foto al ticket',
                                style: TextStyle(
                                  color: colors.onAccentOnDark,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Two tactile Bento secondary action tiles
          Row(
            children: [
              Expanded(
                child: _BentoActionTile(
                  icon: Icons.photo_library_rounded,
                  label: 'Galería',
                  subtitle: 'Elegir foto',
                  onTap: () {
                    HapticFeedback.lightImpact();
                    cubit.scanFromOrigin(ReceiptImageOrigin.gallery);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BentoActionTile(
                  icon: Icons.edit_note_rounded,
                  label: 'A mano',
                  subtitle: 'Sin foto',
                  onTap: () {
                    HapticFeedback.lightImpact();
                    cubit.startManualReceipt();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          // Recent bills fill only the remaining viewport space (no scrolling).
          const Expanded(
            child: _RecentHistoryPreview(),
          ),
        ],
      ),
    );
  }
}

class _BentoActionTile extends StatelessWidget {
  const _BentoActionTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    return Material(
      color: colors.card,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.hairline),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.inset,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, size: 20, color: colors.ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.ink,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentHistoryPreview extends StatelessWidget {
  const _RecentHistoryPreview();

  static const double _rowHeight = 64;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    return BlocBuilder<HistoryCubit, HistoryState>(
      builder: (context, state) {
        if (state is! HistoryLoaded) {
          return const SizedBox.shrink();
        }
        final entries = state.entries;
        if (entries.isEmpty) {
          return LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxHeight < 96) {
                return const SizedBox.shrink();
              }
              return Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: colors.hairline),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.receipt_long_rounded,
                      size: 28,
                      color: colors.inkMuted.withAlpha(150),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Aquí aparecerán tus cuentas recientes',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: colors.inkMuted,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'CUENTAS RECIENTES',
                  style: TextStyle(
                    color: colors.inkMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                  onPressed: () => _openFullHistory(context),
                  child: const Text('Ver todo'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Fit only complete rows inside the available viewport height
                  // so the home screen never scrolls or overflows.
                  final fitCount =
                      ((constraints.maxHeight - 1) ~/ (_rowHeight + 1))
                          .clamp(0, entries.length);
                  if (fitCount == 0) {
                    return const SizedBox.shrink();
                  }
                  final visible =
                      entries.take(fitCount).toList(growable: false);
                  return Align(
                    alignment: Alignment.topCenter,
                    child: Material(
                      color: colors.card,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                        side: BorderSide(color: colors.hairline),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < visible.length; i++) ...[
                            SizedBox(
                              height: _rowHeight,
                              child: InkWell(
                                onTap: () =>
                                    _reopenSavedBill(context, visible[i].id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 19,
                                        backgroundColor: colors.inset,
                                        child: Icon(
                                          Icons.receipt_long_rounded,
                                          size: 18,
                                          color: colors.vermut,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              visible[i].title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w700,
                                                color: colors.ink,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${visible[i].itemCount} art.'
                                              ' · '
                                              '${visible[i].participantCount}'
                                              ' comensales',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: colors.inkMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        visible[i].grandTotal.format(),
                                        style: AppTheme.tabularPriceStyle(
                                          const TextStyle(fontSize: 15),
                                          fontWeight: FontWeight.w800,
                                          color: colors.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (i < visible.length - 1)
                              Divider(
                                height: 1,
                                indent: 64,
                                endIndent: 14,
                                color: colors.hairline,
                              ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openFullHistory(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const HistoryPage(),
      ),
    );
    if (context.mounted) {
      unawaited(context.read<HistoryCubit>().loadHistory());
    }
  }

  Future<void> _reopenSavedBill(BuildContext context, String billId) async {
    final result = await context.read<HistoryCubit>().loadBillById(billId);
    if (!context.mounted) return;
    if (result case Success(:final value)) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BlocProvider<BillSplitterCubit>(
            create: (_) => sl<BillSplitterCubit>()..loadBill(value),
            child: const BillTablePage(),
          ),
        ),
      );
      if (context.mounted) {
        unawaited(context.read<HistoryCubit>().loadHistory());
      }
    }
  }
}

class _EditableReceiptView extends StatelessWidget {
  const _EditableReceiptView({required this.state});

  final ReceiptScannerLoaded state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.amitasColors;
    final cubit = context.read<ReceiptScannerCubit>();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _promptEditTitle(context, cubit),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  state.title,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.edit_outlined,
                                size: 16,
                                color: colors.inkMuted,
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            state.detectedDiscount != null
                                ? '${state.items.length} artículos · '
                                    'Dto. -${state.detectedDiscount!.format()}'
                                : '${state.items.length} artículos detectados',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    state.netItemsTotal.format(),
                    style: AppTheme.tabularPriceStyle(
                      const TextStyle(fontSize: 22, letterSpacing: -0.5),
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (state.hasDiscrepancy && state.reportedTotal != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.pendingSoft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.pending.withAlpha(90)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: colors.pending,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      () {
                        final diff = state.totalDiscrepancy!;
                        final deltaLabel = diff.isNegative
                            ? 'Faltan ${diff.abs.format()}'
                            : 'Sobran ${diff.abs.format()}';
                        return '$deltaLabel respecto al total impreso '
                            '(${state.reportedTotal!.format()}). '
                            'Toca cualquier línea para corregirla.';
                      }(),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.pending,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: state.items.isEmpty
              ? Center(
                  child: Text(
                    'Pulsa "+ Plato" para añadir líneas a la cuenta.',
                    style: TextStyle(color: colors.inkMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: state.items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = state.items[index];
                    return Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                        onTap: () => _editItem(context, cubit, item),
                        leading: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.inset,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            '${item.quantity}x',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: colors.ink,
                            ),
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: colors.ink,
                          ),
                        ),
                        subtitle: Text(
                          item.allocationMode == ItemAllocationMode.perUnit &&
                                  item.quantity > 1
                              ? 'Por unidades'
                              : 'Individual o al centro',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.inkMuted,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item.totalPrice.format(),
                              style: AppTheme.tabularPriceStyle(
                                const TextStyle(fontSize: 15.5),
                                fontWeight: FontWeight.w800,
                                color: colors.ink,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Eliminar línea',
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                cubit.removeItem(item.id);
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                size: 19,
                                color: colors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        // Floating elevated bottom action dock
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.dockSurface,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(38),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Material(
                  color: colors.dockOnSurface.withAlpha(22),
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _addItem(context, cubit),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 19,
                            color: colors.dockOnSurface,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Plato',
                            style: TextStyle(
                              color: colors.dockOnSurface,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accentOnDark,
                      foregroundColor: colors.onAccentOnDark,
                      disabledBackgroundColor:
                          colors.dockOnSurface.withAlpha(32),
                      disabledForegroundColor:
                          colors.dockOnSurface.withAlpha(110),
                    ),
                    onPressed: state.items.isEmpty
                        ? null
                        : () {
                            unawaited(HapticFeedback.mediumImpact());
                            unawaited(_proceedToTable(context, state));
                          },
                    icon: const Icon(Icons.arrow_forward_rounded, size: 19),
                    label: const Text('Repartir cuenta'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _addItem(
    BuildContext context,
    ReceiptScannerCubit cubit,
  ) async {
    final result = await showItemEditorSheet(
      context,
      currencyCode: state.currencyCode,
    );
    if (result == null) return;
    cubit.addItem(
      name: result.name,
      totalPrice: result.totalPrice,
      quantity: result.quantity,
      allocationMode: result.allocationMode,
    );
  }

  Future<void> _editItem(
    BuildContext context,
    ReceiptScannerCubit cubit,
    BillItem item,
  ) async {
    final result = await showItemEditorSheet(
      context,
      existingItem: item,
      currencyCode: state.currencyCode,
    );
    if (result == null) return;
    cubit.updateItem(
      item.copyWith(
        name: result.name,
        totalPrice: result.totalPrice,
        quantity: result.quantity,
        allocationMode: result.allocationMode,
      ),
    );
  }

  Future<void> _promptEditTitle(
    BuildContext context,
    ReceiptScannerCubit cubit,
  ) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _ReceiptTitleDialog(initialTitle: state.title),
    );
    if (updated != null && updated.trim().isNotEmpty) {
      cubit.updateTitle(updated);
    }
  }

  Future<void> _proceedToTable(
    BuildContext context,
    ReceiptScannerLoaded loaded,
  ) async {
    final now = DateTime.now().toUtc();
    final profile = context.read<UserProfileCubit?>()?.currentProfile;
    var bill = loaded.toBill(
      id: 'bill_${now.microsecondsSinceEpoch}',
      createdAt: now,
    );
    if (profile != null && bill.participants.isEmpty) {
      bill = bill.copyWith(participants: [profile.toHostParticipant()]);
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider<BillSplitterCubit>(
          create: (_) => sl<BillSplitterCubit>()..loadBill(bill),
          child: const BillTablePage(),
        ),
      ),
    );
    if (context.mounted) {
      unawaited(context.read<HistoryCubit>().loadHistory());
    }
  }
}

class _ReceiptTitleDialog extends StatefulWidget {
  const _ReceiptTitleDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_ReceiptTitleDialog> createState() => _ReceiptTitleDialogState();
}

class _ReceiptTitleDialogState extends State<_ReceiptTitleDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nombre del restaurante'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

void _showReceiptPhotoDialog(BuildContext context, String imagePath) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Foto del ticket'),
          leading: IconButton(
            tooltip: 'Cerrar',
            onPressed: () => Navigator.of(dialogContext).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ),
        body: InteractiveViewer(
          maxScale: 5,
          child: Center(
            child: Image.file(
              File(imagePath),
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    ),
  );
}
