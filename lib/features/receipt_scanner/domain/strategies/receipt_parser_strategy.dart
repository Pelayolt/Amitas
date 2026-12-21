import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/parsed_receipt.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';

/// Strategy contract (Open/Closed Principle) for converting coordinate-tagged
/// OCR fragments into a structured [ParsedReceipt].
abstract interface class ReceiptParserStrategy {
  /// Stable identifier for this parser strategy (e.g. `spanish_receipt`).
  String get id;

  /// Parses raw OCR [blocks] into a [ParsedReceipt] without throwing domain
  /// exceptions.
  Result<ParsedReceipt, Failure> parse(
    List<RawTextBlock> blocks, {
    String currencyCode = Money.defaultCurrency,
  });
}
