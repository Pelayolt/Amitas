import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/summary_export/presentation/cubit/summary_export_cubit.dart';
import 'package:amitas/features/summary_export/presentation/cubit/summary_export_state.dart';
import 'package:amitas/features/summary_export/presentation/widgets/bill_summary_card.dart';
import 'package:amitas/features/summary_export/presentation/widgets/png_capture_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Displays the visual summary card and provides 1-tap PNG export (WhatsApp),
/// formatted text sharing, and offline SQLite saving.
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

class _SummaryExportPageState extends State<SummaryExportPage> {
  final GlobalKey _cardBoundaryKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return BlocProvider<SummaryExportCubit>(
      create: (_) => sl<SummaryExportCubit>(),
      child: BlocConsumer<SummaryExportCubit, SummaryExportState>(
        listener: (context, state) {
          switch (state) {
            case SummaryExportSuccess(:final message):
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(message)));
              // Refresh local history list if HistoryCubit is present above.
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
                  onPressed:
                      isBusy ? null : () => cubit.saveToHistory(widget.bill),
                  icon: const Icon(Icons.bookmark_add_outlined),
                ),
              ],
            ),
            body: SafeArea(
              child: Column(
                children: [
                  if (state is SummaryExportBusy)
                    const LinearProgressIndicator(minHeight: 3),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: RepaintBoundary(
                        key: _cardBoundaryKey,
                        child: BillSummaryCard(
                          bill: widget.bill,
                          summary: widget.summary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context)
                          .colorScheme
                          .outlineVariant
                          .withAlpha(130),
                    ),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          isBusy ? null : () => _exportPng(context, cubit),
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Compartir tarjeta PNG'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isBusy
                                ? null
                                : () => cubit.shareAsText(
                                      bill: widget.bill,
                                      summary: widget.summary,
                                    ),
                            icon: const Icon(Icons.chat_bubble_outline),
                            label: const Text('Texto WhatsApp'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isBusy
                                ? null
                                : () => cubit.saveToHistory(widget.bill),
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('Guardar'),
                          ),
                        ),
                      ],
                    ),
                  ],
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
