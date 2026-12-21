import 'dart:io';

import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/pages/bill_table_page.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/history/presentation/cubit/history_state.dart';
import 'package:amitas/features/history/presentation/pages/history_page.dart';
import 'package:amitas/features/receipt_scanner/data/datasources/receipt_image_picker.dart';
import 'package:amitas/features/receipt_scanner/data/repositories/fake_ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/presentation/cubit/receipt_scanner_cubit.dart';
import 'package:amitas/features/receipt_scanner/presentation/cubit/receipt_scanner_state.dart';
import 'package:amitas/features/receipt_scanner/presentation/widgets/item_editor_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// App landing screen implementing the instant offline-first flow:
/// Photo / Gallery -> Editable list of receipt items -> Tactile Table.
class ReceiptCapturePage extends StatelessWidget {
  /// Creates a [ReceiptCapturePage].
  const ReceiptCapturePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ReceiptScannerCubit, ReceiptScannerState>(
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('A Mitas'),
            actions: [
              if (state is ReceiptScannerLoaded &&
                  state.sourceImagePath != null &&
                  File(state.sourceImagePath!).existsSync())
                IconButton(
                  tooltip: 'Ver foto del ticket',
                  onPressed: () => _showReceiptPhotoDialog(
                    context,
                    state.sourceImagePath!,
                  ),
                  icon: const Icon(Icons.image_search_rounded),
                ),
              if (state is ReceiptScannerLoaded)
                IconButton(
                  tooltip: 'Escanear otro ticket',
                  onPressed: () => context.read<ReceiptScannerCubit>().reset(),
                  icon: const Icon(Icons.document_scanner_outlined),
                ),
              IconButton(
                tooltip: 'Historial offline',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const HistoryPage(),
                    ),
                  );
                },
                icon: const Icon(Icons.history_rounded),
              ),
            ],
          ),
          body: SafeArea(
            child: switch (state) {
              ReceiptScannerInitial() => const _InitialCaptureView(),
              ReceiptScannerScanning(:final statusMessage) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(
                        statusMessage,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              ReceiptScannerError(:final failure) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 44,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              failure.message,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: () =>
                                  context.read<ReceiptScannerCubit>().reset(),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Volver a intentar'),
                            ),
                            const SizedBox(height: 8),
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
        );
      },
    );
  }
}

class _InitialCaptureView extends StatelessWidget {
  const _InitialCaptureView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cubit = context.read<ReceiptScannerCubit>();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.centerLeft,
                  child: CircleAvatar(
                    radius: 28,
                    backgroundColor: AppTheme.brandSeed.withAlpha(28),
                    child: const Icon(
                      Icons.receipt_long_rounded,
                      color: AppTheme.brandSeed,
                      size: 30,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Foto al ticket y a repartir',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sin cuentas, sin nube y al céntimo. El OCR corre 100 % en '
                  'tu móvil.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: () =>
                      cubit.scanFromOrigin(ReceiptImageOrigin.camera),
                  icon: const Icon(Icons.camera_alt_rounded),
                  label: const Text('Hacer foto al ticket'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            cubit.scanFromOrigin(ReceiptImageOrigin.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Galería'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: cubit.startManualReceipt,
                        icon: const Icon(Icons.edit_note_rounded),
                        label: const Text('A mano'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Probar al instante (tickets de ejemplo)',
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.restaurant_rounded, size: 18),
              label: const Text('Pulpería O Faro'),
              onPressed: () =>
                  cubit.scanDemoPreset(FakeReceiptPreset.galicianPulperia),
            ),
            ActionChip(
              avatar: const Icon(Icons.local_offer_outlined, size: 18),
              label: const Text('Brasería (-10 %)'),
              onPressed: () =>
                  cubit.scanDemoPreset(FakeReceiptPreset.tpvWithDiscount),
            ),
            ActionChip(
              avatar: const Icon(Icons.shopping_basket_outlined, size: 18),
              label: const Text('Supermercado'),
              onPressed: () =>
                  cubit.scanDemoPreset(FakeReceiptPreset.supermarketTicket),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const _RecentHistoryPreview(),
      ],
    );
  }
}

class _RecentHistoryPreview extends StatelessWidget {
  const _RecentHistoryPreview();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocBuilder<HistoryCubit, HistoryState>(
      builder: (context, state) {
        if (state is! HistoryLoaded || state.entries.isEmpty) {
          return const SizedBox.shrink();
        }
        final recent = state.entries.take(3).toList(growable: false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Cuentas recientes',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const HistoryPage(),
                      ),
                    );
                  },
                  child: const Text('Ver todo'),
                ),
              ],
            ),
            for (final entry in recent) ...[
              Card(
                child: ListTile(
                  title: Text(
                    entry.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${entry.itemCount} art. · '
                    '${entry.participantCount} comensales',
                  ),
                  trailing: Text(
                    entry.grandTotal.format(),
                    style: AppTheme.tabularPriceStyle(
                      theme.textTheme.titleMedium,
                    ),
                  ),
                  onTap: () => _reopenSavedBill(context, entry.id),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    );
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
    }
  }
}

class _EditableReceiptView extends StatelessWidget {
  const _EditableReceiptView({required this.state});

  final ReceiptScannerLoaded state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cubit = context.read<ReceiptScannerCubit>();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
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
                                    fontWeight: FontWeight.w700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.edit_outlined, size: 16),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            state.detectedDiscount != null
                                ? '${state.items.length} artículos · '
                                    'Dto. -${state.detectedDiscount!.format()}'
                                : '${state.items.length} artículos detectados',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    state.netItemsTotal.format(),
                    style: AppTheme.tabularPriceStyle(
                      theme.textTheme.titleLarge,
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
                color: AppTheme.pendingAmber.withAlpha(28),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppTheme.pendingAmber.withAlpha(90),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppTheme.pendingAmber,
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
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.pendingAmber,
                        fontWeight: FontWeight.w600,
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
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: state.items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = state.items[index];
                    return Card(
                      child: ListTile(
                        onTap: () => _editItem(context, cubit, item),
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: theme.colorScheme.secondaryContainer,
                          child: Text(
                            '${item.quantity}x',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          item.allocationMode == ItemAllocationMode.perUnit &&
                                  item.quantity > 1
                              ? 'Por unidades'
                              : 'Individual o al centro',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item.totalPrice.format(),
                              style: AppTheme.tabularPriceStyle(
                                theme.textTheme.titleMedium,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Eliminar línea',
                              onPressed: () => cubit.removeItem(item.id),
                              icon: const Icon(Icons.close_rounded, size: 20),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(
              top: BorderSide(
                color: theme.colorScheme.outlineVariant.withAlpha(130),
              ),
            ),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => _addItem(context, cubit),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Plato'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: state.items.isEmpty
                      ? null
                      : () => _proceedToTable(context, state),
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('Repartir cuenta'),
                ),
              ),
            ],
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

  void _proceedToTable(
    BuildContext context,
    ReceiptScannerLoaded loaded,
  ) {
    final now = DateTime.now().toUtc();
    final bill = loaded.toBill(
      id: 'bill_${now.microsecondsSinceEpoch}',
      createdAt: now,
    );

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider<BillSplitterCubit>(
          create: (_) => sl<BillSplitterCubit>()..loadBill(bill),
          child: const BillTablePage(),
        ),
      ),
    );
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
