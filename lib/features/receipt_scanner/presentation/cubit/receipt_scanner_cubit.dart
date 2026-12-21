import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/receipt_scanner/data/datasources/receipt_image_picker.dart';
import 'package:amitas/features/receipt_scanner/data/repositories/fake_ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/parsed_receipt.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/receipt_parser_strategy.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/spanish_receipt_parser_strategy.dart';
import 'package:amitas/features/receipt_scanner/domain/usecases/scan_receipt_use_case.dart';
import 'package:amitas/features/receipt_scanner/presentation/cubit/receipt_scanner_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// BLoC Cubit orchestrating offline photo capture, OCR scanning, and manual
/// correction of receipt items before moving to the table split screen.
final class ReceiptScannerCubit extends Cubit<ReceiptScannerState> {
  /// Creates a [ReceiptScannerCubit].
  ReceiptScannerCubit({
    required ScanReceiptUseCase scanReceiptUseCase,
    required ReceiptImagePicker imagePicker,
    ReceiptParserStrategy parserStrategy = const SpanishReceiptParserStrategy(),
  })  : _scanReceiptUseCase = scanReceiptUseCase,
        _imagePicker = imagePicker,
        _parserStrategy = parserStrategy,
        super(const ReceiptScannerInitial());

  final ScanReceiptUseCase _scanReceiptUseCase;
  final ReceiptImagePicker _imagePicker;
  final ReceiptParserStrategy _parserStrategy;
  int _nextManualItemSeq = 1;

  /// Picks a photo from [origin] (camera or gallery) and runs local OCR.
  Future<void> scanFromOrigin(ReceiptImageOrigin origin) async {
    final pickResult = await _imagePicker.pickImagePath(origin);
    switch (pickResult) {
      case Err(:final failure):
        emit(ReceiptScannerError(failure));
      case Success(:final value):
        if (value == null) return; // User cancelled picker.
        await scanImagePath(value);
    }
  }

  /// Runs local OCR and coordinate parsing on [imagePath].
  Future<void> scanImagePath(String imagePath) async {
    emit(
      const ReceiptScannerScanning(
        statusMessage: 'Mejorando imagen y leyendo ticket en local...',
      ),
    );
    final result = await _scanReceiptUseCase(imagePath);
    _emitParsedResult(result, sourceImagePath: imagePath);
  }

  /// Loads a realistic bundled Spanish receipt fixture through the real
  /// [ReceiptParserStrategy] (ideal for emulator testing or instant demos).
  void scanDemoPreset(FakeReceiptPreset preset) {
    emit(
      const ReceiptScannerScanning(
        statusMessage: 'Analizando ticket de ejemplo...',
      ),
    );
    final blocks = FakeOcrRepository.blocksForPreset(preset);
    final result = _parserStrategy.parse(blocks);
    _emitParsedResult(result);
  }

  /// Starts an empty manual receipt ready for adding dishes by hand.
  void startManualReceipt({String title = 'Cuenta'}) {
    emit(ReceiptScannerLoaded(title: title, items: const []));
  }

  /// Updates the merchant/bill title in the loaded receipt.
  void updateTitle(String title) {
    final current = state;
    if (current is! ReceiptScannerLoaded) return;
    emit(current.copyWith(title: title));
  }

  /// Adds a manually entered [BillItem] to the loaded receipt.
  void addItem({
    required String name,
    required Money totalPrice,
    int quantity = 1,
    ItemAllocationMode? allocationMode,
  }) {
    final current = state;
    if (current is! ReceiptScannerLoaded) return;
    final cleanName = name.trim();
    if (cleanName.isEmpty || totalPrice.isNegative || quantity < 1) return;

    final id = 'i_m_${_nextManualItemSeq++}_${current.items.length + 1}';
    final newItem = BillItem(
      id: id,
      name: cleanName,
      totalPrice: totalPrice,
      quantity: quantity,
      allocationMode: allocationMode,
    );
    emit(current.copyWith(items: [...current.items, newItem]));
  }

  /// Replaces an existing [BillItem] after manual correction.
  void updateItem(BillItem updated) {
    final current = state;
    if (current is! ReceiptScannerLoaded) return;
    final items = [
      for (final item in current.items)
        if (item.id == updated.id) updated else item,
    ];
    emit(current.copyWith(items: items));
  }

  /// Removes a line item by [itemId].
  void removeItem(String itemId) {
    final current = state;
    if (current is! ReceiptScannerLoaded) return;
    final items = current.items.where((item) => item.id != itemId).toList();
    emit(current.copyWith(items: items));
  }

  /// Resets the scanner flow back to the initial capture view.
  void reset() => emit(const ReceiptScannerInitial());

  void _emitParsedResult(
    Result<ParsedReceipt, Failure> result, {
    String? sourceImagePath,
  }) {
    switch (result) {
      case Success(:final value):
        emit(
          ReceiptScannerLoaded(
            title: value.merchantName ?? 'Cuenta',
            items: value.items,
            currencyCode: value.currencyCode,
            reportedTotal: value.reportedTotal,
            detectedDiscount: value.detectedDiscount,
            sourceImagePath: sourceImagePath,
            warnings: value.warnings,
          ),
        );
      case Err(:final failure):
        emit(ReceiptScannerError(failure));
    }
  }
}
