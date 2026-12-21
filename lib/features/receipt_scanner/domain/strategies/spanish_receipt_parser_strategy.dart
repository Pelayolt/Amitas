import 'dart:math' as math;

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/parsed_receipt.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/receipt_parser_strategy.dart';

/// Coordinate-based OCR receipt parser tailored for Spanish restaurant, bar,
/// and supermarket receipts.
///
/// Key capabilities:
/// - Compensates mild photo skew using the median block rotation angle.
/// - Clusters fragmented OCR blocks into visual rows by Y-axis proximity while
///   preventing vertically stacked blocks in the same column from colliding.
/// - Handles Spanish comma decimals (`12,50`), dot decimals (`12.50`), OCR
///   decimal spacing (`12, 50`), trailing tax codes (`0,85 A`), `P.UNIT +
///   IMPORTE` columns, two-line supermarket pricing (`6 x 0,65  3,90`),
///   decimal TPV quantities (`2,00 CAÑA`), and dish names starting with years
///   or brand numbers (`1906 RESERVA`).
/// - Filters subtotals, IVA tax breakdowns, payment methods, change lines,
///   captures the printed `TOTAL` (`reportedTotal`), and extracts negative
///   discount lines into `detectedDiscount`.
final class SpanishReceiptParserStrategy implements ReceiptParserStrategy {
  /// Creates a [SpanishReceiptParserStrategy].
  const SpanishReceiptParserStrategy();

  @override
  String get id => 'spanish_receipt';

  static final RegExp _separatorOnlyRegex = RegExp(r'^[-=_*•·.~+|/\\:\s]+$');

  static final RegExp _ocrDecimalSpaceRegex = RegExp(
    r'(\d)([.,])\s+(\d{2})(?=$|\s|€|EUR\b)',
    caseSensitive: false,
  );

  // Matches a monetary token at the right end of a row, optionally followed
  // by `€`/`EUR` or a single supermarket tax marker (`A`..`G`, `*`, `#`).
  static final RegExp _trailingPriceRegex = RegExp(
    r'(?:^|\s)([+-]?\s*(?:\d{1,3}(?:[.,]\d{3})*[.,]\d{2}|\d+[.,]\d{2}|\d+\s*(?:€|EUR)))(?:\s*(?:€|EUR))?(?:\s+(?:[A-G]|[*#]))?$',
    caseSensitive: false,
  );

  // Matches a secondary unit price expression at the right end after stripping
  // the line total, e.g. `4 x 2,50`, `x 2,50`, or standalone `2,50`.
  static final RegExp _trailingQtyUnitPriceRegex = RegExp(
    r'(?:^|\s)(\d{1,2})\s*(?:UDS?\.?\s*)?[xX*@]\s*(\d{1,3}(?:[.,]\d{3})*[.,]\d{2}|\d+[.,]\d{2})(?:\s*(?:€|EUR))?$',
    caseSensitive: false,
  );

  static final RegExp _trailingWeightUnitPriceRegex = RegExp(
    r'(?:^|\s)\d+[.,]\d{1,3}\s*(?:KG|G|GR|L|ML|CL)\s*[xX*@]\s*(\d{1,3}(?:[.,]\d{3})*[.,]\d{2}|\d+[.,]\d{2})(?:\s*(?:€|EUR))?$',
    caseSensitive: false,
  );

  static final RegExp _trailingBareUnitPriceRegex = RegExp(
    r'(?:^|\s)(?:[xX*@]\s*)?(\d{1,3}(?:[.,]\d{3})*[.,]\d{2}|\d+[.,]\d{2})(?:\s*(?:€|EUR))?$',
    caseSensitive: false,
  );

  static final RegExp _leadingQtyWithXRegex = RegExp(
    r'^(\d{1,2})\s*[xX*]\s+(.+)$',
  );

  static final RegExp _leadingXQtyRegex = RegExp(
    r'^[xX*]\s*(\d{1,2})\s+(.+)$',
  );

  static final RegExp _leadingDecimalQtyRegex = RegExp(
    r'^(\d{1,2})[.,]00\s+(.+)$',
  );

  static final RegExp _leadingIntegerQtyRegex = RegExp(
    r'^(\d{1,2})\s+(.+)$',
  );

  static final RegExp _ivaRateRowStartRegex = RegExp(
    r'^\d{1,2}(?:[.,]\d{1,2})?\s*%',
  );

  static final RegExp _weightOnlyRegex = RegExp(
    r'^\d+[.,]\d{1,3}\s*(?:KG|G|GR|L|ML|CL)$',
    caseSensitive: false,
  );

  static final RegExp _dateOrTimeRegex = RegExp(
    r'\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b|\b\d{1,2}:\d{2}(?::\d{2})?\b',
  );

  static final RegExp _hasLettersRegex = RegExp('[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]');

  static const List<String> _tableHeaderKeywords = [
    'CANT',
    'UD',
    'UDS',
    'UNID',
    'CONCEPTO',
    'DESCRIPCION',
    'ARTICULO',
    'PRODUCTO',
    'P.UNIT',
    'P.U',
    'PVP',
    'PRECIO',
    'IMPORTE',
    'TOTAL',
  ];

  static const List<String> _boilerplateKeywords = [
    'FACTURA',
    'SIMPLIFICADA',
    'TICKET',
    'NIF',
    'CIF',
    'TEL',
    'TFNO',
    'TELEFONO',
    'MOVIL',
    'CALLE',
    'AVDA',
    'AVENIDA',
    'PLAZA',
    'RUA',
    'FECHA',
    'HORA',
    'MESA',
    'COMENSAL',
    'CAMARERO',
    'ATENDIDO',
    'SERIE',
    'WWW.',
    'HTTP',
    'IVA INCL',
    'GRACIAS',
    'COPIA',
    'DUPLICADO',
    'CLIENTE',
    'PROFORMA',
  ];

  static const List<String> _nonItemSummaryKeywords = [
    'BASE IMPONIBLE',
    'BASE IMP',
    'BASE 4',
    'BASE 10',
    'BASE 21',
    'CUOTA IVA',
    'CUOTA ',
    'TIPO IVA',
    'DESGLOSE',
    'IVA INCL',
    'I.V.A',
    'IMP. IVA',
    'TARJETA',
    'VISA',
    'MASTERCARD',
    'AMEX',
    'CONTACTLESS',
    'EFECTIVO',
    'METALICO',
    'CONTADO',
    'BIZUM',
    'ENTREGADO',
    'RECIBIDO',
    'PAGADO',
    'CAMBIO',
    'A DEVOLVER',
    'DEVOLUCION',
    'PROPINA',
    'GRACIAS',
    'COPIA CLIENTE',
    'OPERACION',
    'AUTORIZACION',
    'TERMINAL',
    'COMERCIO',
    'TOTAL ARTICULOS',
    'TOTAL UDS',
    'TOTAL UNIDADES',
    'NUM. ARTICULOS',
    'N. ARTICULOS',
    'TOTAL LINEAS',
  ];

  static const List<String> _subtotalKeywords = [
    'SUBTOTAL',
    'SUB-TOTAL',
    'SUB TOTAL',
    'SUMA PARCIAL',
    'PARCIAL',
  ];

  static const List<String> _discountKeywords = [
    'DESCUENTO',
    'DTO',
    'DESC.',
    'PROMO',
    'PROMOCION',
    'CUPON',
    'VALE ',
    'AHORRO',
    'BONIFICACION',
  ];

  static const List<String> _totalExactLabels = [
    'TOTAL',
    'TOTAL A PAGAR',
    'A PAGAR',
    'IMPORTE TOTAL',
    'TOTAL IMPORTE',
    'TOTAL EUR',
    'TOTAL EUROS',
    'TOTAL TICKET',
    'TOTAL FACTURA',
    'TOTAL CON IVA',
    'TOTAL IVA INCL',
    'TOTAL IVA INCLUIDO',
    'TOTAL NETO',
    'GRAN TOTAL',
    'TOTAL COMPRA',
    'TOTAL CUENTA',
  ];

  @override
  Result<ParsedReceipt, Failure> parse(
    List<RawTextBlock> blocks, {
    String currencyCode = Money.defaultCurrency,
  }) {
    if (currencyCode.length != 3) {
      return Err(
        ValidationFailure(
          message: 'Código de moneda inválido: $currencyCode.',
          code: 'invalid_currency',
        ),
      );
    }

    final usableBlocks = blocks
        .where((block) {
          final trimmed = block.text.trim();
          return trimmed.isNotEmpty && !_separatorOnlyRegex.hasMatch(trimmed);
        })
        .toList(growable: false);

    if (usableBlocks.isEmpty) {
      return const Err(
        OcrFailure(
          message: 'No se ha detectado texto legible en el ticket.',
          code: 'ocr_empty_receipt',
        ),
      );
    }

    final rows = _clusterIntoRows(usableBlocks);
    final items = <BillItem>[];
    String? merchantName;
    Money? reportedTotal;
    Money? subtotalFallback;
    var detectedDiscountCents = 0;

    var hasPassedHeader = false;
    var reachedFinalTotal = false;
    var expectingTotalPriceOnNextRow = false;
    String? pendingUnpricedName;

    for (final row in rows) {
      final rawRowText = row.joinedText;
      final normalizedFull = _normalizeForMatching(rawRowText);

      // If previous row was a bare `TOTAL` label without a price on the same
      // line, capture a standalone price on the immediately following row.
      if (expectingTotalPriceOnNextRow) {
        expectingTotalPriceOnNextRow = false;
        final standalone = _extractStandalonePrice(
          rawRowText,
          currencyCode: currencyCode,
        );
        if (standalone != null && !standalone.isNegative) {
          reportedTotal = standalone;
          continue;
        }
      }

      if (_isTableHeaderRow(normalizedFull)) {
        hasPassedHeader = true;
        pendingUnpricedName = null;
        continue;
      }

      final priceExtraction = _extractTrailingPrice(
        rawRowText,
        currencyCode: currencyCode,
      );

      // Capture merchant name near the top before items/headers/totals.
      if (merchantName == null &&
          !hasPassedHeader &&
          items.isEmpty &&
          !reachedFinalTotal &&
          priceExtraction == null &&
          _looksLikeMerchantName(rawRowText, normalizedFull)) {
        merchantName = _cleanDescription(rawRowText);
        continue;
      }

      final labelBeforePrice = priceExtraction != null
          ? _normalizeForMatching(priceExtraction.remainingText)
          : normalizedFull;

      if (_isTotalRow(labelBeforePrice)) {
        pendingUnpricedName = null;
        reachedFinalTotal = true;
        if (priceExtraction != null && !priceExtraction.price.isNegative) {
          reportedTotal = priceExtraction.price;
        } else {
          expectingTotalPriceOnNextRow = true;
        }
        continue;
      }

      if (_isSubtotalRow(labelBeforePrice)) {
        pendingUnpricedName = null;
        if (priceExtraction != null && !priceExtraction.price.isNegative) {
          subtotalFallback = priceExtraction.price;
        }
        continue;
      }

      if (_isNonItemSummaryRow(normalizedFull, labelBeforePrice)) {
        pendingUnpricedName = null;
        continue;
      }

      if (reachedFinalTotal) {
        // Ignore payment receipts, IVA breakdown tables, and footers below
        // the final TOTAL line.
        continue;
      }

      if (priceExtraction == null) {
        if (_looksLikePendingItemName(rawRowText, normalizedFull)) {
          pendingUnpricedName = _cleanDescription(rawRowText);
        } else {
          pendingUnpricedName = null;
        }
        continue;
      }

      final linePrice = priceExtraction.price;

      // Negative priced rows or explicit discount rows become bill discounts
      // rather than negative BillItems.
      if (linePrice.isNegative || _isDiscountRow(labelBeforePrice)) {
        detectedDiscountCents += linePrice.abs.cents;
        pendingUnpricedName = null;
        continue;
      }

      final parsedLine = _parseItemDescriptionAndQuantity(
        remainingText: priceExtraction.remainingText,
        lineTotal: linePrice,
        pendingUnpricedName: pendingUnpricedName,
        currencyCode: currencyCode,
      );
      pendingUnpricedName = null;

      if (parsedLine == null) {
        continue;
      }

      items.add(
        BillItem(
          id: 'i_${items.length + 1}',
          name: parsedLine.name,
          quantity: parsedLine.quantity,
          totalPrice: linePrice,
        ),
      );
    }

    if (items.isEmpty) {
      return const Err(
        OcrFailure(
          message: 'No se encontraron artículos con precio en el ticket.',
          code: 'ocr_no_items_found',
        ),
      );
    }

    final resolvedTotal = reportedTotal ?? subtotalFallback;
    final detectedDiscount = detectedDiscountCents > 0
        ? Money.fromCents(detectedDiscountCents, currencyCode: currencyCode)
        : null;

    final provisionalReceipt = ParsedReceipt(
      items: items,
      currencyCode: currencyCode,
      merchantName: merchantName,
      reportedTotal: resolvedTotal,
      detectedDiscount: detectedDiscount,
    );

    final warnings = <String>[];
    if (provisionalReceipt.hasDiscrepancy && resolvedTotal != null) {
      warnings.add(
        'La suma de artículos (${provisionalReceipt.netItemsTotal.format()}) '
        'difiere del total del ticket (${resolvedTotal.format()}). '
        'Revisa las líneas detectadas.',
      );
    }

    return Success(
      ParsedReceipt(
        items: items,
        currencyCode: currencyCode,
        merchantName: merchantName,
        reportedTotal: resolvedTotal,
        detectedDiscount: detectedDiscount,
        warnings: warnings,
      ),
    );
  }

  List<_VisualRow> _clusterIntoRows(List<RawTextBlock> blocks) {
    final medianAngle = _computeMedianSkewAngle(blocks);
    final angleRad = -medianAngle * math.pi / 180.0;
    final cosA = math.cos(angleRad);
    final sinA = math.sin(angleRad);

    final heights = [
      for (final b in blocks)
        if (b.boundingBox.height > 0) b.boundingBox.height,
    ]..sort();
    final medianHeight = heights.isEmpty
        ? 20.0
        : heights[heights.length ~/ 2];

    final projected = [
      for (final block in blocks)
        _ProjectedBlock(
          block: block,
          rx: (block.boundingBox.centerX * cosA) -
              (block.boundingBox.centerY * sinA),
          ry: (block.boundingBox.centerX * sinA) +
              (block.boundingBox.centerY * cosA),
        ),
    ]..sort((a, b) {
        final yCmp = a.ry.compareTo(b.ry);
        if (yCmp != 0) return yCmp;
        return a.rx.compareTo(b.rx);
      });

    final rows = <_VisualRow>[];

    for (final candidate in projected) {
      _VisualRow? bestRow;
      var bestDistance = double.infinity;

      for (final row in rows) {
        final distance = (candidate.ry - row.anchorY).abs();
        final lineHeight = math.min(
          row.averageHeight,
          candidate.block.boundingBox.height > 0
              ? candidate.block.boundingBox.height
              : medianHeight,
        );
        final yTolerance = math.max(medianHeight * 0.55, lineHeight * 0.55);

        final isWithinY = distance <= yTolerance ||
            (medianAngle == 0 &&
                row.blocks.any(
                  (existing) => candidate.block.boundingBox
                      .overlapsVertically(existing.block.boundingBox),
                ));
        if (!isWithinY) continue;

        // Prevent merging vertically stacked blocks that sit in the same
        // horizontal column.
        final collidesHorizontally = row.blocks.any(
          (existing) => candidate.block.boundingBox
              .overlapsHorizontally(existing.block.boundingBox),
        );
        if (collidesHorizontally) continue;

        if (distance < bestDistance) {
          bestDistance = distance;
          bestRow = row;
        }
      }

      if (bestRow != null) {
        bestRow.add(candidate);
      } else {
        rows.add(_VisualRow(candidate));
      }
    }

    rows.sort((a, b) => a.anchorY.compareTo(b.anchorY));
    for (final row in rows) {
      row.blocks.sort((a, b) => a.rx.compareTo(b.rx));
    }
    return rows;
  }

  double _computeMedianSkewAngle(List<RawTextBlock> blocks) {
    final nonZeroAngles = [
      for (final block in blocks)
        if (block.angle.abs() > 0.5 && block.angle.abs() < 35.0) block.angle,
    ]..sort();
    if (nonZeroAngles.length < 2) return 0;
    return nonZeroAngles[nonZeroAngles.length ~/ 2];
  }

  _PriceExtraction? _extractTrailingPrice(
    String rawText, {
    required String currencyCode,
  }) {
    final normalized = _normalizeOcrDecimalSpaces(rawText.trim());
    final match = _trailingPriceRegex.firstMatch(normalized);
    if (match == null) return null;

    final rawPrice = match.group(1)!.replaceAll(' ', '');
    final money = Money.tryParse(rawPrice, currencyCode: currencyCode);
    if (money == null) return null;

    final remaining = normalized.substring(0, match.start).trim();
    return _PriceExtraction(price: money, remainingText: remaining);
  }

  Money? _extractStandalonePrice(
    String rawText, {
    required String currencyCode,
  }) {
    final extraction = _extractTrailingPrice(
      rawText,
      currencyCode: currencyCode,
    );
    if (extraction == null) return null;
    if (extraction.remainingText.isNotEmpty) return null;
    return extraction.price;
  }

  _ParsedLineItem? _parseItemDescriptionAndQuantity({
    required String remainingText,
    required Money lineTotal,
    required String? pendingUnpricedName,
    required String currencyCode,
  }) {
    var working = remainingText.trim();
    int? extractedQty;

    // 1. Check trailing `qty x unitPrice` (e.g. `CERVEZA 6 x 0,65` or
    //    sub-line `6 x 0,65`).
    final qtyUnitMatch = _trailingQtyUnitPriceRegex.firstMatch(working);
    if (qtyUnitMatch != null) {
      final parsedQty = int.tryParse(qtyUnitMatch.group(1)!);
      if (parsedQty != null && parsedQty >= 1 && parsedQty <= 99) {
        extractedQty = parsedQty;
        working = working.substring(0, qtyUnitMatch.start).trim();
      }
    } else {
      // 2. Check trailing weight pricing (`0,250 kg x 18,00`).
      final weightMatch = _trailingWeightUnitPriceRegex.firstMatch(working);
      if (weightMatch != null) {
        working = working.substring(0, weightMatch.start).trim();
      } else {
        // 3. Check trailing standalone unit price column (`4 CAÑA 2,50`).
        final unitMatch = _trailingBareUnitPriceRegex.firstMatch(working);
        if (unitMatch != null) {
          final prefix = working.substring(0, unitMatch.start).trim();
          final parsedUnit = Money.tryParse(
            unitMatch.group(1)!,
            currencyCode: currencyCode,
          );
          if (prefix.isNotEmpty &&
              parsedUnit != null &&
              !parsedUnit.isNegative) {
            working = prefix;
          }
        }
      }
    }

    // 4. Extract leading quantity from the left column (`4 CAÑA`, `4x CAÑA`,
    //    `2,00 CAÑA`, `x4 CAÑA`) while protecting brand years like `1906`.
    if (extractedQty == null && working.isNotEmpty) {
      final qtyExtraction = _extractLeadingQuantity(working);
      extractedQty = qtyExtraction.quantity;
      working = qtyExtraction.remaining;
    }

    // Remove pure weight fragments left over on two-line supermarket rows.
    if (_weightOnlyRegex.hasMatch(working)) {
      working = '';
    }

    var cleanName = _cleanDescription(working);

    // 5. Pair two-line supermarket rows (`NAME` on line 1, `6 x 0,65 3,90`
    //    on line 2).
    if (cleanName.isEmpty || !_hasLettersRegex.hasMatch(cleanName)) {
      if (pendingUnpricedName != null && pendingUnpricedName.isNotEmpty) {
        cleanName = pendingUnpricedName;
      } else {
        return null;
      }
    }

    return _ParsedLineItem(
      name: cleanName,
      quantity: extractedQty ?? 1,
    );
  }

  ({int? quantity, String remaining}) _extractLeadingQuantity(String text) {
    final withX = _leadingQtyWithXRegex.firstMatch(text);
    if (withX != null) {
      final qty = int.tryParse(withX.group(1)!);
      if (qty != null && qty >= 1 && qty <= 99) {
        return (quantity: qty, remaining: withX.group(2)!.trim());
      }
    }

    final xLeading = _leadingXQtyRegex.firstMatch(text);
    if (xLeading != null) {
      final qty = int.tryParse(xLeading.group(1)!);
      if (qty != null && qty >= 1 && qty <= 99) {
        return (quantity: qty, remaining: xLeading.group(2)!.trim());
      }
    }

    final decimalQty = _leadingDecimalQtyRegex.firstMatch(text);
    if (decimalQty != null) {
      final qty = int.tryParse(decimalQty.group(1)!);
      if (qty != null && qty >= 1 && qty <= 99) {
        return (quantity: qty, remaining: decimalQty.group(2)!.trim());
      }
    }

    final intQty = _leadingIntegerQtyRegex.firstMatch(text);
    if (intQty != null) {
      final qty = int.tryParse(intQty.group(1)!);
      final rest = intQty.group(2)!.trim();
      final normalizedRest = _normalizeForMatching(rest);
      // Avoid misinterpreting soft drink brand "7 UP" as 7 units of "UP".
      final isSevenUpBrand = qty == 7 &&
          (normalizedRest == 'UP' || normalizedRest.startsWith('UP '));
      if (!isSevenUpBrand &&
          qty != null &&
          qty >= 1 &&
          qty <= 99 &&
          _hasLettersRegex.hasMatch(rest)) {
        return (quantity: qty, remaining: rest);
      }
    }

    return (quantity: null, remaining: text);
  }

  bool _isTableHeaderRow(String normalizedFull) {
    var hits = 0;
    for (final keyword in _tableHeaderKeywords) {
      if (_containsWholeToken(normalizedFull, keyword)) {
        hits += 1;
      }
    }
    return hits >= 2;
  }

  bool _isTotalRow(String normalizedLabel) {
    final cleaned = normalizedLabel
        .replaceAll(RegExp('[():€*]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return false;
    if (_isSubtotalRow(cleaned)) return false;
    if (cleaned.contains('ARTICULO') ||
        cleaned.contains('UNIDAD') ||
        cleaned.contains('UDS') ||
        cleaned.contains('LINEA')) {
      return false;
    }

    for (final exact in _totalExactLabels) {
      if (cleaned == exact || cleaned.startsWith('$exact ')) {
        return true;
      }
    }
    return false;
  }

  bool _isSubtotalRow(String normalizedLabel) {
    for (final keyword in _subtotalKeywords) {
      if (normalizedLabel.contains(keyword)) return true;
    }
    return false;
  }

  bool _isDiscountRow(String normalizedLabel) {
    for (final keyword in _discountKeywords) {
      if (normalizedLabel.contains(keyword)) return true;
    }
    return false;
  }

  bool _isNonItemSummaryRow(String normalizedFull, String normalizedLabel) {
    if (_ivaRateRowStartRegex.hasMatch(normalizedFull)) return true;
    if (_dateOrTimeRegex.hasMatch(normalizedFull) &&
        !_hasLettersRegex.hasMatch(normalizedLabel)) {
      return true;
    }

    for (final keyword in _nonItemSummaryKeywords) {
      if (normalizedFull.contains(keyword) ||
          normalizedLabel.contains(keyword)) {
        return true;
      }
    }

    // Standalone IVA line such as `IVA 10%  3,60` or `IVA  3,60`.
    if (RegExp(r'(?:^|\s)IVA(?:\s|$|\d|%)').hasMatch(normalizedLabel)) {
      return true;
    }
    return false;
  }

  bool _looksLikeMerchantName(String rawText, String normalizedFull) {
    if (rawText.trim().length < 3) return false;
    if (!_hasLettersRegex.hasMatch(rawText)) return false;
    if (_dateOrTimeRegex.hasMatch(rawText)) return false;
    if (normalizedFull.startsWith('C/')) return false;
    for (final keyword in _boilerplateKeywords) {
      if (normalizedFull.contains(keyword)) return false;
    }
    return true;
  }

  bool _looksLikePendingItemName(String rawText, String normalizedFull) {
    if (rawText.trim().length < 2) return false;
    if (!_hasLettersRegex.hasMatch(rawText)) return false;
    if (_dateOrTimeRegex.hasMatch(rawText)) return false;
    if (normalizedFull.startsWith('C/')) return false;
    for (final keyword in _boilerplateKeywords) {
      if (normalizedFull.contains(keyword)) return false;
    }
    for (final keyword in _nonItemSummaryKeywords) {
      if (normalizedFull.contains(keyword)) return false;
    }
    return true;
  }

  String _normalizeOcrDecimalSpaces(String input) {
    return input.replaceAllMapped(
      _ocrDecimalSpaceRegex,
      (m) => '${m.group(1)}${m.group(2)}${m.group(3)}',
    );
  }

  String _cleanDescription(String input) {
    return input
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[-:*•·.\s]+'), '')
        .replaceAll(RegExp(r'[-:*•·\s]+$'), '')
        .trim();
  }

  static bool _containsWholeToken(String text, String token) {
    final escaped = RegExp.escape(token);
    return RegExp('(?:^|\\s)$escaped(?:\\s|\$|\\.|/)').hasMatch(text);
  }

  static String _normalizeForMatching(String input) {
    final upper = input.toUpperCase();
    final buffer = StringBuffer();
    for (var i = 0; i < upper.length; i++) {
      final ch = upper[i];
      buffer.write(
        switch (ch) {
          'Á' || 'À' || 'Â' || 'Ä' => 'A',
          'É' || 'È' || 'Ê' || 'Ë' => 'E',
          'Í' || 'Ì' || 'Î' || 'Ï' => 'I',
          'Ó' || 'Ò' || 'Ô' || 'Ö' => 'O',
          'Ú' || 'Ù' || 'Û' || 'Ü' => 'U',
          'Ñ' => 'N',
          'Ç' => 'C',
          _ => ch,
        },
      );
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

final class _ProjectedBlock {
  const _ProjectedBlock({
    required this.block,
    required this.rx,
    required this.ry,
  });

  final RawTextBlock block;
  final double rx;
  final double ry;
}

final class _VisualRow {
  _VisualRow(_ProjectedBlock first)
      : blocks = [first],
        _sumY = first.ry,
        _sumHeight = first.block.boundingBox.height;

  final List<_ProjectedBlock> blocks;
  double _sumY;
  double _sumHeight;

  double get anchorY => _sumY / blocks.length;

  double get averageHeight =>
      _sumHeight > 0 ? _sumHeight / blocks.length : 20.0;

  void add(_ProjectedBlock block) {
    blocks.add(block);
    _sumY += block.ry;
    _sumHeight += block.block.boundingBox.height;
  }

  String get joinedText => blocks
      .map((b) => b.block.text.trim())
      .where((t) => t.isNotEmpty)
      .join(' ');
}

final class _PriceExtraction {
  const _PriceExtraction({
    required this.price,
    required this.remainingText,
  });

  final Money price;
  final String remainingText;
}

final class _ParsedLineItem {
  const _ParsedLineItem({
    required this.name,
    required this.quantity,
  });

  final String name;
  final int quantity;
}
