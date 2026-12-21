import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:flutter/material.dart';

/// Result payload returned by [showItemEditorSheet].
final class ItemEditorResult {
  /// Creates an [ItemEditorResult].
  const ItemEditorResult({
    required this.name,
    required this.totalPrice,
    required this.quantity,
    required this.allocationMode,
  });

  /// Edited item description.
  final String name;

  /// Exact edited line total in cents.
  final Money totalPrice;

  /// Quantity of units (`>= 1`).
  final int quantity;

  /// Chosen allocation mode (`perUnit` or `shared`).
  final ItemAllocationMode allocationMode;
}

/// Opens a bottom sheet to create or edit a [BillItem] with exact cent parsing.
Future<ItemEditorResult?> showItemEditorSheet(
  BuildContext context, {
  BillItem? existingItem,
  String currencyCode = Money.defaultCurrency,
}) {
  return showModalBottomSheet<ItemEditorResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _ItemEditorSheetContent(
      existingItem: existingItem,
      currencyCode: currencyCode,
    ),
  );
}

class _ItemEditorSheetContent extends StatefulWidget {
  const _ItemEditorSheetContent({
    required this.currencyCode,
    this.existingItem,
  });

  final BillItem? existingItem;
  final String currencyCode;

  @override
  State<_ItemEditorSheetContent> createState() =>
      _ItemEditorSheetContentState();
}

class _ItemEditorSheetContentState extends State<_ItemEditorSheetContent> {
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late int _quantity;
  late ItemAllocationMode _mode;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final item = widget.existingItem;
    _nameController = TextEditingController(text: item?.name ?? '');
    _priceController = TextEditingController(
      text: item != null ? _centsToEditableText(item.totalPrice.cents) : '',
    );
    _quantity = item?.quantity ?? 1;
    _mode = item?.allocationMode ?? ItemAllocationMode.shared;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Introduce el nombre del artículo.');
      return;
    }

    final parsedPrice = Money.tryParse(
      _priceController.text,
      currencyCode: widget.currencyCode,
    );
    if (parsedPrice == null || parsedPrice.isNegative) {
      setState(
        () => _errorText = 'Introduce un importe válido (ej. 12,50).',
      );
      return;
    }

    final resolvedMode =
        _quantity <= 1 ? ItemAllocationMode.shared : _mode;

    Navigator.of(context).pop(
      ItemEditorResult(
        name: name,
        totalPrice: parsedPrice,
        quantity: _quantity,
        allocationMode: resolvedMode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existingItem != null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isEditing ? 'Editar artículo' : 'Añadir artículo',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.sentences,
            autofocus: !isEditing,
            decoration: const InputDecoration(
              labelText: 'Plato o producto',
              hintText: 'Ej. Pulpo á feira, Caña Estrella...',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _priceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Importe total (${widget.currencyCode})',
                    hintText: '12,50',
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withAlpha(110),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: _quantity > 1
                            ? () => setState(() {
                                  _quantity -= 1;
                                  if (_quantity == 1) {
                                    _mode = ItemAllocationMode.shared;
                                  }
                                })
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      Text(
                        '${_quantity}x',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: _quantity < 99
                            ? () => setState(() {
                                  final wasSingle = _quantity == 1;
                                  _quantity += 1;
                                  if (wasSingle) {
                                    _mode = ItemAllocationMode.perUnit;
                                  }
                                })
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_quantity > 1) ...[
            const SizedBox(height: 12),
            SegmentedButton<ItemAllocationMode>(
              segments: const [
                ButtonSegment(
                  value: ItemAllocationMode.perUnit,
                  label: Text('Por unidades'),
                  icon: Icon(Icons.looks_one_outlined),
                ),
                ButtonSegment(
                  value: ItemAllocationMode.shared,
                  label: Text('Al centro'),
                  icon: Icon(Icons.groups_outlined),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (selection) {
                setState(() => _mode = selection.first);
              },
            ),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorText!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.check),
            label: Text(isEditing ? 'Guardar cambios' : 'Añadir al ticket'),
          ),
        ],
      ),
    );
  }

  static String _centsToEditableText(int cents) {
    final whole = cents ~/ 100;
    final frac = (cents.abs() % 100).toString().padLeft(2, '0');
    return '$whole,$frac';
  }
}
