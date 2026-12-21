import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/summary_export/presentation/cubit/summary_export_cubit.dart';
import 'package:amitas/features/summary_export/presentation/cubit/summary_export_state.dart';
import 'package:amitas/features/summary_export/presentation/widgets/bill_summary_card.dart';
import 'package:amitas/features/summary_export/presentation/widgets/png_capture_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Displays the boutique receipt summary card with a subtle print-reveal
/// entrance and provides 1-tap PNG export, WhatsApp text sharing, and offline
/// SQLite saving.
class SummaryExportPage extends StatefulWidget {
  /// Creates a [SummaryExportPage].
  const SummaryExportPage({
    required this.bill,
    required this.summary,
    super.key,
  });

  /// Bill being summarized and exported.
  final Bill bill;

  /// Verified penny-exact summary.
  final BillSplitSummary summary;

  @override
  State<SummaryExportPage> createState() => _SummaryExportPageState();
}

class _SummaryExportPageState extends State<SummaryExportPage>
    with SingleTickerProviderStateMixin {
  final GlobalKey _cardBoundaryKey = GlobalKey();
  late final AnimationController _revealController;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    )..forward();
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -0.06),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _revealController, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _revealController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;

    return BlocProvider<SummaryExportCubit>(
      create: (_) => sl<SummaryExportCubit>(),
      child: BlocConsumer<SummaryExportCubit, SummaryExportState>(
        listener: (context, state) {
          switch (state) {
            case SummaryExportSuccess(:final message):
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(message)));
              context.read<HistoryCubit?>()?.loadHistory();
            case SummaryExportError(:final failure):
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(failure.message),
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                );
            case SummaryExportIdle() || SummaryExportBusy():
              break;
          }
        },
        builder: (context, state) {
          final isBusy = state is SummaryExportBusy;
          final cubit = context.read<SummaryExportCubit>();

          return Scaffold(
            appBar: AppBar(
              title: const Text('Resumen de cuenta'),
              actions: [
                IconButton(
                  tooltip: 'Guardar en historial local',
                  style: IconButton.styleFrom(
                    backgroundColor: colors.inset,
                    foregroundColor: colors.ink,
                    minimumSize: const Size(38, 38),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: isBusy
                      ? null
                      : () {
                          HapticFeedback.lightImpact();
                          cubit.saveToHistory(widget.bill);
                        },
                  icon: const Icon(Icons.bookmark_add_outlined, size: 20),
                ),
                const SizedBox(width: 12),
              ],
            ),
            body: SafeArea(
              child: Column(
                children: [
                  if (state is SummaryExportBusy)
                    LinearProgressIndicator(
                      minHeight: 3,
                      color: colors.vermut,
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      child: FadeTransition(
                        opacity: _revealController,
                        child: SlideTransition(
                          position: _slideAnimation,
                          child: RepaintBoundary(
                            key: _cardBoundaryKey,
                            child: BillSummaryCard(
                              bill: widget.bill,
                              summary: widget.summary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: colors.hairline),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(24),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        onPressed: isBusy
                            ? null
                            : () {
                                HapticFeedback.mediumImpact();
                                _exportPng(context, cubit);
                              },
                        icon: const Icon(Icons.image_outlined, size: 20),
                        label: const Text('Compartir tarjeta PNG'),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isBusy
                                  ? null
                                  : () {
                                      HapticFeedback.lightImpact();
                                      cubit.shareAsText(
                                        bill: widget.bill,
                                        summary: widget.summary,
                                      );
                                    },
                              icon: const Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 18,
                              ),
                              label: const Text('Texto WhatsApp'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isBusy
                                  ? null
                                  : () {
                                      HapticFeedback.lightImpact();
                                      cubit.saveToHistory(widget.bill);
                                    },
                              icon: const Icon(Icons.save_outlined, size: 18),
                              label: const Text('Guardar'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _exportPng(
    BuildContext context,
    SummaryExportCubit cubit,
  ) async {
    final captureResult =
        await PngCaptureHelper.captureBoundaryToPng(_cardBoundaryKey);
    if (!context.mounted) return;

    switch (captureResult) {
      case Success(:final value):
        await cubit.shareAsPng(
          pngBytes: value,
          bill: widget.bill,
          summary: widget.summary,
        );
      case Err(:final failure):
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(failure.message),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
    }
  }
}
