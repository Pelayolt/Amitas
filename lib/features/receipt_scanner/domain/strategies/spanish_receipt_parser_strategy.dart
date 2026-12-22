import 'dart:math' as math;

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/parsed_receipt.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/receipt_parser_strategy.dart';

/// Coordinate-based OCR receipt parser engineered for real-world Spanish
/// restaurant, tapas bar, and supermarket receipts.
///
/// Key capabilities:
/// - **Multi-angle row clustering optimizer:** evaluates ML Kit's width-
///   weighted skew angle plus a fine angle sweep (`-6°..+6°`) in rotated
///   coordinates, automatically choosing the alignment that reconciles best
///   with the printed `TOTAL` and minimizes orphan price tokens.
/// - **Thermal-paper OCR error healing:** recovers `12,50E` (`€` read as `E`),
///   `12,5O` (`0` read as `O`), `l2,50` (`1` read as `l`/`I`), `12'50`,
///   `12, 50`, trailing minus `3,50-`, leading `€12,50`, faded-comma prices
///   in the right price column (`12 50`), and trailing IVA columns (`10%`,
///   `(21%)`, `A`/`B`/`T1`).
/// - **Full Spanish TPV & supermarket layout coverage:** supports `QTY DESC
///   TOTAL`, `QTY DESC P.UNIT TOTAL`, `DESC QTY P.UNIT TOTAL`, Mercadona/Lidl
///   2-line packs & weights, wrapped 2-line dish names, barcode/SKU stripping,
///   mathematical `qty * unitPrice == lineTotal` cross-checking, and brand
///   protection (`1906`, `7 UP`).
/// - **Strict noise filtering:** prevents header `TOTAL` words, dates/times,
///   table numbers, IVA tables, card slips, and `0,00 €` modifiers from
///   polluting the dish list.
final class SpanishReceiptParserStrategy implements ReceiptParserStrategy {
  /// Creates a [SpanishReceiptParserStrategy].
  const SpanishReceiptParserStrategy();

  @override
  String get id => 'spanish_receipt';

  static const List<double> _sweepAngles = [
    -6.0,
    -4.5,
    -3.0,
    -2.0,
    -1.0,
    1.0,
    2.0,
    3.0,
    4.5,
    6.0,
  ];

  static final RegExp _separatorOnlyRegex = RegExp(r'^[-=_*•·.~+|/\\:\s]+$');

  static final RegExp _ocrDecimalSpaceRegex = RegExp(
    r'(\d)([.,;:])\s+(\d{2})(?=$|\s|€|EUR\b|E\b)',
    caseSensitive: false,
  );

  // Strips trailing IVA% / tax marker columns sitting AFTER the line total on
  // many Spanish TPV receipts (e.g. `19,50 10%`, `19,50 (21%)`,
  // `19,50 IVA 10%`, `0,95 A`, `3,90 T1`, `12,50 *`).
  static final RegExp _trailingTaxColumnRegex = RegExp(
    r'(?:\s+(?:IVA\s*)?\(?\d{1,2}(?:[.,]\d{1,2})?\s*%\)?|\s+(?:T[0-4]|[A-G]|[*#+]))+$',
    caseSensitive: false,
  );

  // Matches a monetary token at the right end of a row (supporting leading or
  // trailing `€`/`EUR`, OCR `E` attached to decimals like `12,50E`, trailing
  // minus `3,50-`, apostrophe decimals `12'50`, and OCR O/l digit confusions).
  static final RegExp _trailingPriceRegex = RegExp(
    r'(?:^|\s)([+-]?\s*(?:(?:€|EUR)\s*)?(?:[0-9OolI]{1,3}(?:[.,][0-9OolI]{3})*[.,\x27;][0-9OolIS]{2}|[0-9OolI]+[.,\x27;][0-9OolIS]{2}|[0-9OolI]+[.,][0-9OolI]\s*(?:€|EUR)|[0-9OolI]+\s*(?:€|EUR))-?)(?:\s*(?:€|EUR)|[€EA-G*#]){0,2}$',
    caseSensitive: false,
  );

  // Matches a faded-comma price inside the rightmost price block itself
  // (e.g. `19 50`, `2 50 €`, `-3 50`) when the tiny decimal comma disappeared.
  static final RegExp _fadedCommaBlockRegex = RegExp(
    r'^(?:(?:€|EUR)\s*)?([+-]?\s*\d{1,3})\s+(\d{2})(-?)(?:\s*(?:€|EUR|E|[A-G]|[*#]))?$',
    caseSensitive: false,
  );

  // Matches `19 50 €` explicitly anchored by currency symbol on a single line.
  static final RegExp _trailingFadedCommaWithCurrencyRegex = RegExp(
    r'(?:^|\s)([+-]?\s*\d{1,3})\s+(\d{2})\s*(?:€|EUR)$',
    caseSensitive: false,
  );

  // Matches `6 x 0,65` or `6 UDS x 0,65` at end of remaining text.
  static final RegExp _trailingQtyUnitPriceRegex = RegExp(
    r'(?:^|\s)(\d{1,2})\s*(?:UDS?\.?\s*)?[xX*@]\s*(?:(?:€|EUR)\s*)?([0-9OolI]{1,3}(?:[.,][0-9OolI]{3})*[.,\x27][0-9OolIS]{2}|[0-9OolI]+[.,\x27][0-9OolIS]{2})(?:\s*(?:€|EUR|E))?$',
    caseSensitive: false,
  );

  // Matches `0,250 kg x 18,00 €/kg` or `0,250 kg x 18,00`.
  static final RegExp _trailingWeightUnitPriceRegex = RegExp(
    r'(?:^|\s)\d+[.,]\d{1,3}\s*(?:KG|G|GR|L|ML|CL)\s*[xX*@]\s*(?:(?:€|EUR)\s*)?(\d{1,3}(?:[.,]\d{3})*[.,]\d{2}|\d+[.,]\d{2})(?:\s*(?:€|EUR)(?:/(?:KG|G|L))?)?$',
    caseSensitive: false,
  );

  // Matches Spanish `DESC  QTY  P.UNIT` (e.g. `CAÑA ESTRELLA  4  2,50`).
  static final RegExp _trailingDescQtyAndUnitRegex = RegExp(
    r'(?:^|\s)(\d{1,2})(?:[.,]00)?\s+(?:(?:€|EUR)\s*)?([0-9OolI]{1,3}(?:[.,][0-9OolI]{3})*[.,\x27][0-9OolIS]{2}|[0-9OolI]+[.,\x27][0-9OolIS]{2})(?:\s*(?:€|EUR|E))?$',
    caseSensitive: false,
  );

  // Matches trailing standalone unit price column (`4 CAÑA 2,50` or `0,42`).
  static final RegExp _trailingBareUnitPriceRegex = RegExp(
    r'(?:^|\s)(?:[xX*@]\s*)?(?:(?:€|EUR)\s*)?([0-9OolI]{1,3}(?:[.,][0-9OolI]{3})*[.,\x27][0-9OolIS]{2}|[0-9OolI]+[.,\x27][0-9OolIS]{2})(?:\s*(?:€|EUR|E))?$',
    caseSensitive: false,
  );

  // Matches trailing `4x` or `x4` after description (`CAÑA ESTRELLA 4x`).
  static final RegExp _trailingQtySuffixRegex = RegExp(
    r'(?:^|\s)(?:(\d{1,2})\s*[xX*]|[xX*]\s*(\d{1,2}))$',
  );

  // Strips leading supermarket barcode / product SKU (5..14 digits), while
  // protecting 4-digit beer/wine years like `1906`.
  static final RegExp _leadingBarcodeRegex = RegExp(r'^\d{5,14}\s+(.+)$');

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

  static final RegExp _tableOrTicketNumberRegex = RegExp(
    r'\b(?:MESA|TAULA|TICKET|FACTURA|FATURA|FRA|COMANDA|PEDIDO|CAJA|TPV|COMENSAL(?:ES|S)?|PAX|DOC|SERIE)\s*[:#./-]?\s*[A-Z0-9/-]*\d',
    caseSensitive: false,
  );

  static final RegExp _postalCodeRegex = RegExp(r'\bC\.?P\.?\s*\d{5}\b');

  static final RegExp _hasLettersRegex = RegExp('[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]');

  static const List<String> _tableHeaderKeywords = [
    'CANT',
    'QUANT',
    'UD',
    'UDS',
    'UNID',
    'CONCEPTO',
    'DESCRIPCION',
    'DESCRIPCIO',
    'ARTICULO',
    'PRODUCTO',
    'P.UNIT',
    'P.U',
    'PVP',
    'PRECIO',
    'PREU',
    'IMPORTE',
    'IMPORT',
    'TOTAL',
    'IVA',
  ];

  static const List<String> _sectionDividerLabels = [
    'ENTRANTES',
    'PRIMEROS',
    'SEGUNDOS',
    'BEBIDAS',
    'POSTRES',
    'CAFES',
    'COPAS',
    'RACIONES',
    'TAPAS',
    'BOCADILLOS',
    'VINOS',
    'CERVEZAS',
    'BARRA',
    'TERRAZA',
    'COCINA',
    'ALIMENTACION',
    'FRUTERIA',
    'CARNICERIA',
    'PESCADERIA',
    'PANADERIA',
  ];

  static const List<String> _boilerplateKeywords = [
    'FACTURA',
    'SIMPLIFICADA',
    'TICKET',
    'NIF',
    'CIF',
    'N.I.F',
    'C.I.F',
    'TEL',
    'TFNO',
    'TELEFONO',
    'MOVIL',
    'CALLE ',
    'AVDA',
    'AVENIDA',
    'PLAZA ',
    'RUA ',
    'PASEO ',
    'FECHA',
    'DATA:',
    'DATA ',
    'HORA',
    'CAMARERO',
    'CAMBRER',
    'ATENDIDO',
    'SERIE',
    'FRA.',
    'FRA ',
    'WWW.',
    'HTTP',
    '@',
    'IVA INCL',
    'GRACIAS',
    'OBRIGADO',
    'VOLTE SEMPRE',
    'COPIA',
    'DUPLICADO',
    'CLIENTE',
    'CONTRIBUINTE',
    'NIPC',
    'FATURA',
    'CONSULTA DE MESA',
    'NAO SERVE DE FATURA',
    'PROCESADO POR',
    'PROFORMA',
    'NO VALIDO',
    'CONSERVE',
    'RECLAMACION',
  ];

  static const List<String> _nonItemSummaryKeywords = [
    'BASE IMPONIBLE',
    'BASE IMP',
    'BASE LMP',
    'BASE 4',
    'BASE 10',
    'BASE 21',
    'CUOTA IVA',
    'CUOTA ',
    'TIPO IVA',
    'DESGLOSE',
    'RESUMO IVA',
    'RESUMO DE IVA',
    'INCIDENCIA',
    'TAXA ',
    'ISENTO',
    'IVA INCL',
    'I.V.A',
    'IMP. IVA',
    'TOTAL IVA',
    'TOTAL BASE',
    'TOTAL TAX',
    'TOTAL VAT',
    'TARJETA',
    'CARTAO',
    'MULTIBANCO',
    'MB WAY',
    'MBWAY',
    'DEBITO',
    'CREDITO',
    'VISA',
    'MASTERCARD',
    'AMEX',
    'CONTACTLESS',
    'APROBADA',
    'EFECTIVO',
    'METALICO',
    'CONTADO',
    'NUMERARIO',
    'DINHEIRO',
    'BIZUM',
    'ENTREGADO',
    'RECIBIDO',
    'PAGADO',
    'PAGAMENTO',
    'PAGO',
    'CAMBIO',
    'TROCO',
    'A DEVOLVER',
    'DEVOLUCION',
    'CASH',
    'CHANGE',
    'TENDERED',
    'CARD',
    'PAYMENT',
    'PROPINA',
    'GRACIAS',
    'OBRIGADO',
    'COPIA CLIENTE',
    'OPERACION',
    'AUTORIZACION',
    'TERMINAL',
    'COMERCIO',
    'TOTAL ARTICULOS',
    'TOTAL ARTIGOS',
    'TOTAL UDS',
    'TOTAL UNIDADES',
    'NUM. ARTICULOS',
    'N. ARTICULOS',
    'TOTAL LINEAS',
    'TOTAL PRODUCTOS',
  ];

  static const List<String> _subtotalKeywords = [
    'SUBTOTAL',
    'SUB-TOTAL',
    'SUB TOTAL',
    'SUMA PARCIAL',
    'TOTAL PARCIAL',
    'PARCIAL',
    'TOTAL BRUTO',
    'IMPORTE BRUTO',
    'TOTAL SIN DTO',
  ];

  static const List<String> _discountKeywords = [
    'DESCUENTO',
    'DESCONTO',
    'DTO',
    'DESC.',
    'PROMO',
    'PROMOCION',
    'PROMOCAO',
    'CUPON',
    'VALE ',
    'AHORRO',
    'POUPANCA',
    'BONIFICACION',
  ];

  static const List<String> _totalExactLabels = [
    'TOTAL',
    'TOTAL GERAL',
    'TOTAL A PAGAR',
    'TOTAL LIQUIDAR',
    'A PAGAR',
    'PAGAR',
    'VALOR TOTAL',
    'VALOR A PAGAR',
    'IMPORTE TOTAL',
    'TOTAL IMPORTE',
    'IMPORTE A PAGAR',
    'IMPORTE',
    'TOTAL EUR',
    'TOTAL EUROS',
    'EUR TOTAL',
    'TOTAL TICKET',
    'TOTAL FACTURA',
    'TOTAL FATURA',
    'TOTAL CONTA',
    'TOTAL CUENTA',
    'TOTAL COMPRA',
    'TOTAL CON IVA',
    'TOTAL IVA INCL',
    'TOTAL IVA INCLUIDO',
    'TOTAL IVA INC',
    'TOTAL NETO',
    'TOTAL LIQUIDO',
    'LIQUIDO',
    'GRAN TOTAL',
    'GRAND TOTAL',
    'AMOUNT DUE',
    'BALANCE DUE',
    'MONTANT TOTAL',
    'NET A PAYER',
    'SOMA',
    'SUMA',
    'TOT',
  ];

  static const List<String> _summaryCueTokens = [
    'TOTAL',
    'TOT',
    'SOMA',
    'SUMA',
    'PAGAR',
    'PAGO',
    'PAGAMENTO',
    'CONTA',
    'CUENTA',
    'IMPORTE',
    'VALOR',
    'LIQUIDO',
    'NETO',
    'SUBTOTAL',
    'BRUTO',
    'EUR',
    'EURO',
    'EUROS',
    'MB',
    'MULTIBANCO',
    'VISA',
    'CARD',
    'CASH',
    'EFECTIVO',
    'NUMERARIO',
    'TARJETA',
    'CARTAO',
    'ENTREGADO',
    'CAMBIO',
    'TROCO',
    'IVA',
    'TAX',
    'VAT',
    'BASE',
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

    final usableBlocks = blocks.where((block) {
      final trimmed = block.text.trim();
      return trimmed.isNotEmpty && !_separatorOnlyRegex.hasMatch(trimmed);
    }).toList(growable: false);

    if (usableBlocks.isEmpty) {
      return const Err(
        OcrFailure(
          message: 'No se ha detectado texto legible en el ticket.',
          code: 'ocr_empty_receipt',
        ),
      );
    }

    final primaryAngle = _computeWeightedMedianSkewAngle(usableBlocks);
    final triedAngles = <double>[];
    _ParseHypothesis? best;

    void tryAngle(double angle) {
      if (triedAngles.any((existing) => (existing - angle).abs() < 0.35)) {
        return;
      }
      triedAngles.add(angle);
      final hypothesis = _parseAtAngle(
        usableBlocks,
        angleDeg: angle,
        currencyCode: currencyCode,
      );
      if (hypothesis == null) return;
      if (best == null || hypothesis.score > best!.score) {
        best = hypothesis;
      }
    }

    // 1. Evaluate ML Kit's width-weighted angle and upright 0° first.
    tryAngle(primaryAngle);
    tryAngle(0);

    // 2. If neither achieves an exact cent-for-cent match against printed
    //    TOTAL with zero orphan prices, run a fast multi-angle sweep to
    //    recover receipts where ML Kit reported angle=0 on a tilted photo.
    final needsSweep = best == null ||
        best!.receipt.reportedTotal == null ||
        best!.receipt.hasDiscrepancy ||
        best!.orphanPriceRows > 0;

    if (needsSweep) {
      for (final angle in _sweepAngles) {
        tryAngle(angle);
      }
    }

    if (best == null) {
      return const Err(
        OcrFailure(
          message: 'No se encontraron artículos con precio en el ticket.',
          code: 'ocr_no_items_found',
        ),
      );
    }

    return Success(best!.receipt);
  }

  _ParseHypothesis? _parseAtAngle(
    List<RawTextBlock> usableBlocks, {
    required double angleDeg,
    required String currencyCode,
  }) {
    final clusterResult = _clusterIntoRows(usableBlocks, angleDeg: angleDeg);
    final rows = clusterResult.rows;
    final medianHeight = clusterResult.medianHeight;

    final candidates = <_CandidateParsedItem>[];
    String? merchantName;
    Money? reportedTotal;
    Money? earlyTotalFallback;
    Money? subtotalFallback;
    Money? lastOrphanStandalonePrice;
    var detectedDiscountCents = 0;
    var mathVerifiedCount = 0;
    var orphanPriceRows = 0;

    var hasPassedHeader = false;
    var reachedFinalTotal = false;
    var expectingTotalPriceRowsLeft = 0;
    String? pendingUnpricedName;
    double? pendingUnpricedY;

    for (final row in rows) {
      final rawRowText = row.joinedText;
      final normalizedFull = _normalizeForMatching(rawRowText);

      // Capture a standalone price within 2 rows below a bare `TOTAL` row
      // (tolerating an intermediate `EUR` / currency-only row).
      if (expectingTotalPriceRowsLeft > 0) {
        final standalone = _extractStandalonePrice(
          row,
          currencyCode: currencyCode,
        );
        if (standalone != null && !standalone.isNegative) {
          reportedTotal = standalone;
          expectingTotalPriceRowsLeft = 0;
          continue;
        }
        final isCurrencyOnly =
            RegExp(r'^(?:EUR|EUROS?|€)$').hasMatch(normalizedFull);
        expectingTotalPriceRowsLeft = isCurrencyOnly
            ? expectingTotalPriceRowsLeft
            : expectingTotalPriceRowsLeft - 1;
        if (isCurrencyOnly) continue;
      }

      if (_isTableHeaderRow(normalizedFull)) {
        hasPassedHeader = true;
        pendingUnpricedName = null;
        pendingUnpricedY = null;
        lastOrphanStandalonePrice = null;
        continue;
      }

      final priceExtraction = _extractTrailingPrice(
        row,
        currencyCode: currencyCode,
      );

      // Capture merchant name near the top before headers/items/totals.
      if (merchantName == null &&
          !hasPassedHeader &&
          candidates.isEmpty &&
          !reachedFinalTotal &&
          priceExtraction == null &&
          _looksLikeMerchantName(rawRowText, normalizedFull)) {
        merchantName = _cleanDescription(rawRowText);
        continue;
      }

      final labelBeforePrice = priceExtraction != null
          ? _normalizeForMatching(priceExtraction.remainingText)
          : normalizedFull;

      // Detect printed TOTAL rows (including fuzzy OCR typos & spaced thermal
      // fonts), while guarding against a column header `TOTAL` before items.
      if (_isTotalRow(labelBeforePrice)) {
        pendingUnpricedName = null;
        pendingUnpricedY = null;

        if (candidates.isEmpty) {
          if (priceExtraction == null) {
            // Standalone `TOTAL` column header wrapped onto its own row.
            hasPassedHeader = true;
          } else if (!priceExtraction.price.isNegative) {
            earlyTotalFallback = priceExtraction.price;
          }
          lastOrphanStandalonePrice = null;
          continue;
        }

        reachedFinalTotal = true;
        if (priceExtraction != null && !priceExtraction.price.isNegative) {
          reportedTotal = priceExtraction.price;
          expectingTotalPriceRowsLeft = 0;
        } else if (lastOrphanStandalonePrice != null &&
            !lastOrphanStandalonePrice.isNegative) {
          // Slight tilt placed the printed total price 1 row above `TOTAL`.
          reportedTotal = lastOrphanStandalonePrice;
          expectingTotalPriceRowsLeft = 1;
        } else {
          expectingTotalPriceRowsLeft = 2;
        }
        lastOrphanStandalonePrice = null;
        continue;
      }

      if (_isSubtotalRow(labelBeforePrice)) {
        pendingUnpricedName = null;
        pendingUnpricedY = null;
        lastOrphanStandalonePrice = null;
        if (priceExtraction != null && !priceExtraction.price.isNegative) {
          subtotalFallback = priceExtraction.price;
        }
        continue;
      }

      if (_isNonItemSummaryRow(normalizedFull, labelBeforePrice)) {
        pendingUnpricedName = null;
        pendingUnpricedY = null;
        lastOrphanStandalonePrice = null;
        continue;
      }

      if (reachedFinalTotal) {
        // Ignore payment slips, IVA tables, and footers below final TOTAL.
        continue;
      }

      // Skip boilerplate metadata lines (dates, NIF, phone, table numbers)
      // even if OCR introduced a decimal-like dot in a timestamp or code.
      if (_isBoilerplateMetadataRow(rawRowText, normalizedFull)) {
        pendingUnpricedName = null;
        pendingUnpricedY = null;
        lastOrphanStandalonePrice = null;
        continue;
      }

      if (priceExtraction == null) {
        lastOrphanStandalonePrice = null;
        if (_looksLikePendingItemName(rawRowText, normalizedFull)) {
          pendingUnpricedName = _cleanDescription(rawRowText);
          pendingUnpricedY = row.anchorY;
        } else {
          pendingUnpricedName = null;
          pendingUnpricedY = null;
        }
        continue;
      }

      final linePrice = priceExtraction.price;

      // Negative priced rows or explicit discount rows become bill discounts.
      if (linePrice.isNegative || _isDiscountRow(labelBeforePrice)) {
        detectedDiscountCents += linePrice.abs.cents;
        pendingUnpricedName = null;
        pendingUnpricedY = null;
        lastOrphanStandalonePrice = null;
        continue;
      }

      // Ignore `0,00 €` modifier/comment lines (`SIN HIELO 0,00`).
      if (linePrice.isZero) {
        pendingUnpricedName = null;
        pendingUnpricedY = null;
        lastOrphanStandalonePrice = null;
        continue;
      }

      final canWrapPending = pendingUnpricedName != null &&
          pendingUnpricedY != null &&
          (row.anchorY - pendingUnpricedY) <= (medianHeight * 2.4);

      final parsedLine = _parseItemDescriptionAndQuantity(
        remainingText: priceExtraction.remainingText,
        lineTotal: linePrice,
        pendingUnpricedName: canWrapPending ? pendingUnpricedName : null,
        allowMultiLineNameJoin:
            canWrapPending && (candidates.isNotEmpty || hasPassedHeader),
        currencyCode: currencyCode,
      );
      pendingUnpricedName = null;
      pendingUnpricedY = null;

      if (parsedLine == null) {
        orphanPriceRows += 1;
        lastOrphanStandalonePrice =
            priceExtraction.remainingText.trim().isEmpty ? linePrice : null;
        continue;
      }

      lastOrphanStandalonePrice = null;
      if (parsedLine.mathVerified) {
        mathVerifiedCount += 1;
      }

      candidates.add(
        _CandidateParsedItem(
          item: BillItem(
            id: 'i_${candidates.length + 1}',
            name: parsedLine.name,
            quantity: parsedLine.quantity,
            totalPrice: linePrice,
          ),
          rawLabel: labelBeforePrice,
          rowHeight: row.averageHeight,
          hasSummaryCue: _hasSummaryOrPaymentCue(
            parsedLine.name,
            labelBeforePrice,
          ),
        ),
      );
    }

    if (candidates.isEmpty) {
      return null;
    }

    // Mathematical post-parse reconciliation: proves and strips any undetected
    // TOTAL / SUBTOTAL / payment echo line whose price equals the exact sum of
    // preceding dishes so a receipt total is NEVER added as a dish!
    final reconciled = _reconcileParsedCandidates(
      candidates: candidates,
      reportedTotal: reportedTotal ?? subtotalFallback ?? earlyTotalFallback,
      detectedDiscountCents: detectedDiscountCents,
      medianHeight: medianHeight,
    );

    final items = [
      for (var i = 0; i < reconciled.items.length; i++)
        reconciled.items[i].copyWith(id: 'i_${i + 1}'),
    ];
    if (items.isEmpty) {
      return null;
    }

    final resolvedTotal = reconciled.reportedTotal;
    final detectedDiscount = detectedDiscountCents > 0
        ? Money.fromCents(detectedDiscountCents, currencyCode: currencyCode)
        : null;

    final provisional = ParsedReceipt(
      items: items,
      currencyCode: currencyCode,
      merchantName: merchantName,
      reportedTotal: resolvedTotal,
      detectedDiscount: detectedDiscount,
    );

    final warnings = <String>[];
    if (provisional.hasDiscrepancy && resolvedTotal != null) {
      warnings.add(
        'La suma de artículos (${provisional.netItemsTotal.format()}) '
        'difiere del total del ticket (${resolvedTotal.format()}). '
        'Revisa las líneas detectadas.',
      );
    }

    final receipt = ParsedReceipt(
      items: items,
      currencyCode: currencyCode,
      merchantName: merchantName,
      reportedTotal: resolvedTotal,
      detectedDiscount: detectedDiscount,
      warnings: warnings,
    );

    final score = _scoreHypothesis(
      receipt: receipt,
      mathVerifiedCount: mathVerifiedCount,
      orphanPriceRows: orphanPriceRows,
      anglePenalty: (angleDeg.abs() * 2).round(),
    );

    return _ParseHypothesis(
      receipt: receipt,
      score: score,
      orphanPriceRows: orphanPriceRows,
    );
  }

  int _scoreHypothesis({
    required ParsedReceipt receipt,
    required int mathVerifiedCount,
    required int orphanPriceRows,
    required int anglePenalty,
  }) {
    var score = (receipt.items.length * 45) +
        (mathVerifiedCount * 35) -
        (orphanPriceRows * 65) -
        anglePenalty;

    final reported = receipt.reportedTotal;
    if (reported != null && reported.isPositive) {
      score += 45;
      final diff = receipt.totalDiscrepancy;
      if (diff != null) {
        final absDiff = diff.abs.cents;
        if (absDiff == 0) {
          score += 1200;
        } else {
          final pct = (absDiff * 100) ~/ reported.cents;
          if (pct <= 5) {
            score += 360 - (pct * 45);
          } else if (pct <= 25) {
            score += 90 - (pct * 3);
          } else {
            score -= 180;
          }
        }
      }
    }

    for (final item in receipt.items) {
      if (item.name.length >= 3) score += 8;
      if (item.totalPrice.cents > 0 && item.totalPrice.cents < 100000) {
        score += 8;
      } else {
        score -= 40;
      }
    }

    return score;
  }

  ({List<_VisualRow> rows, double medianHeight}) _clusterIntoRows(
    List<RawTextBlock> blocks, {
    required double angleDeg,
  }) {
    final angleRad = -angleDeg * math.pi / 180.0;
    final cosA = math.cos(angleRad);
    final sinA = math.sin(angleRad);

    final heights = [
      for (final b in blocks)
        if (b.boundingBox.height > 2) b.boundingBox.height,
    ]..sort();
    final medianHeight = heights.isEmpty ? 20.0 : heights[heights.length ~/ 2];

    final projected = [
      for (final block in blocks) _projectBlock(block, cosA: cosA, sinA: sinA),
    ]..sort((a, b) {
        final yCmp = a.ry.compareTo(b.ry);
        if (yCmp != 0) return yCmp;
        return a.rx.compareTo(b.rx);
      });

    // Estimate vertical row pitch from vertically adjacent blocks in the same
    // horizontal column so dense receipts don't merge consecutive lines.
    final pitchSamples = <double>[];
    for (var i = 0; i < projected.length; i++) {
      final curr = projected[i];
      for (var j = i + 1; j < projected.length; j++) {
        final next = projected[j];
        final dy = next.ry - curr.ry;
        if (dy > medianHeight * 3.0) break;
        if (dy >= medianHeight * 0.7 && curr.overlapsHorizontally(next)) {
          pitchSamples.add(dy);
          break;
        }
      }
    }
    pitchSamples.sort();
    final rowPitch = pitchSamples.isEmpty
        ? medianHeight * 1.4
        : pitchSamples[pitchSamples.length ~/ 2];

    final baseTolerance = math.min(medianHeight * 0.65, rowPitch * 0.45);
    final yTolerance =
        baseTolerance.clamp(medianHeight * 0.38, medianHeight * 0.85);

    final rows = <_VisualRow>[];

    for (final candidate in projected) {
      _VisualRow? bestRow;
      var bestDistance = double.infinity;

      for (final row in rows) {
        final distance = (candidate.ry - row.anchorY).abs();
        final lineHeight = math.min(
          row.averageHeight,
          candidate.height > 0 ? candidate.height : medianHeight,
        );
        final effectiveTolerance = math.max(yTolerance, lineHeight * 0.50);

        final isWithinY = distance <= effectiveTolerance ||
            (angleDeg == 0 &&
                distance <= medianHeight * 0.85 &&
                row.blocks.any(
                  (existing) => candidate.block.boundingBox
                      .overlapsVertically(existing.block.boundingBox),
                ));
        if (!isWithinY) continue;

        // Prevent merging vertically stacked blocks in the same horizontal
        // column using rotated X coordinates.
        final collidesHorizontally = row.blocks.any(
          candidate.overlapsHorizontally,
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
    return (rows: rows, medianHeight: medianHeight);
  }

  _ProjectedBlock _projectBlock(
    RawTextBlock block, {
    required double cosA,
    required double sinA,
  }) {
    final box = block.boundingBox;
    final rx = (box.centerX * cosA) - (box.centerY * sinA);
    final ry = (box.centerX * sinA) + (box.centerY * cosA);
    final halfW = box.width / 2.0;
    return _ProjectedBlock(
      block: block,
      rx: rx,
      ry: ry,
      rLeft: rx - halfW,
      rRight: rx + halfW,
      height: box.height,
    );
  }

  /// Computes a width-weighted median skew angle so wide multi-word text lines
  /// dominate over short, noisy 1-token price angles.
  double _computeWeightedMedianSkewAngle(List<RawTextBlock> blocks) {
    final weighted = <({double angle, double weight})>[];
    var totalWeight = 0.0;
    for (final block in blocks) {
      if (block.angle.abs() > 0.4 && block.angle.abs() < 35.0) {
        final w = math.max<double>(1, block.boundingBox.width);
        weighted.add((angle: block.angle, weight: w));
        totalWeight += w;
      }
    }
    if (weighted.length < 2 || totalWeight <= 0) return 0;

    weighted.sort((a, b) => a.angle.compareTo(b.angle));
    var acc = 0.0;
    for (final entry in weighted) {
      acc += entry.weight;
      if (acc >= totalWeight / 2.0) {
        return entry.angle;
      }
    }
    return weighted[weighted.length ~/ 2].angle;
  }

  _PriceExtraction? _extractTrailingPrice(
    _VisualRow row, {
    required String currencyCode,
  }) {
    final rawText = row.joinedText;
    final strippedTax = _stripTrailingTaxColumns(rawText.trim());
    final normalized = _normalizeOcrDecimalSpaces(strippedTax);

    // 1. Standard & OCR-healed trailing decimal/euro price.
    final match = _trailingPriceRegex.firstMatch(normalized);
    if (match != null) {
      final healed = _healOcrPriceToken(match.group(1)!);
      final money = Money.tryParse(healed, currencyCode: currencyCode);
      if (money != null) {
        final remaining = normalized.substring(0, match.start).trim();
        return _PriceExtraction(price: money, remainingText: remaining);
      }
    }

    // 2. Explicit faded-comma price with currency (`19 50 €`).
    final fadedCurrency =
        _trailingFadedCommaWithCurrencyRegex.firstMatch(normalized);
    if (fadedCurrency != null) {
      final intPart = fadedCurrency.group(1)!.replaceAll(' ', '');
      final decPart = fadedCurrency.group(2)!;
      final money = Money.tryParse(
        '$intPart,$decPart',
        currencyCode: currencyCode,
      );
      if (money != null) {
        final remaining = normalized.substring(0, fadedCurrency.start).trim();
        return _PriceExtraction(price: money, remainingText: remaining);
      }
    }

    // 3. Faded-comma price isolated inside the rightmost OCR block (e.g. ML
    //    Kit read a faded `19,50` price column token as `19 50`).
    if (row.blocks.length >= 2) {
      final lastText = _stripTrailingTaxColumns(
        row.blocks.last.block.text.trim(),
      );
      final fadedBlock = _fadedCommaBlockRegex.firstMatch(lastText);
      if (fadedBlock != null) {
        final intPart = fadedBlock.group(1)!.replaceAll(' ', '');
        final decPart = fadedBlock.group(2)!;
        final trailingMinus = fadedBlock.group(3) == '-';
        final sign = trailingMinus && !intPart.startsWith('-') ? '-' : '';
        final money = Money.tryParse(
          '$sign$intPart,$decPart',
          currencyCode: currencyCode,
        );
        if (money != null && money.abs.cents < 500000) {
          final remaining = row.blocks
              .sublist(0, row.blocks.length - 1)
              .map((b) => b.block.text.trim())
              .where((t) => t.isNotEmpty)
              .join(' ')
              .trim();
          return _PriceExtraction(price: money, remainingText: remaining);
        }
      }
    }

    return null;
  }

  Money? _extractStandalonePrice(
    _VisualRow row, {
    required String currencyCode,
  }) {
    final extraction = _extractTrailingPrice(
      row,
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
    required bool allowMultiLineNameJoin,
    required String currencyCode,
  }) {
    var working = remainingText.trim();
    int? extractedQty;
    Money? extractedUnitPrice;
    var mathVerified = false;

    // 0. Strip leading 5..14 digit supermarket barcode/SKU if present.
    final barcodeMatch = _leadingBarcodeRegex.firstMatch(working);
    if (barcodeMatch != null) {
      working = barcodeMatch.group(1)!.trim();
    }

    // 1. Check trailing `qty x unitPrice` (e.g. `CERVEZA 6 x 0,65` or
    //    sub-line `6 x 0,65`).
    final qtyUnitMatch = _trailingQtyUnitPriceRegex.firstMatch(working);
    if (qtyUnitMatch != null) {
      final parsedQty = int.tryParse(qtyUnitMatch.group(1)!);
      final parsedUnit = Money.tryParse(
        _healOcrPriceToken(qtyUnitMatch.group(2)!),
        currencyCode: currencyCode,
      );
      if (parsedQty != null && parsedQty >= 1 && parsedQty <= 99) {
        extractedQty = parsedQty;
        extractedUnitPrice = parsedUnit;
        working = working.substring(0, qtyUnitMatch.start).trim();
        if (parsedUnit != null &&
            parsedUnit.cents * parsedQty == lineTotal.cents) {
          mathVerified = true;
        }
      }
    } else {
      // 2. Check trailing weight pricing (`0,250 kg x 18,00 €/kg`).
      final weightMatch = _trailingWeightUnitPriceRegex.firstMatch(working);
      if (weightMatch != null) {
        working = working.substring(0, weightMatch.start).trim();
        mathVerified = true;
      } else {
        // 3. Check Spanish `DESC  QTY  P.UNIT` (e.g. `CAÑA ESTRELLA 4 2,50`)
        //    verified mathematically against `lineTotal`.
        final descQtyUnitMatch =
            _trailingDescQtyAndUnitRegex.firstMatch(working);
        var matchedDescQtyUnit = false;
        if (descQtyUnitMatch != null) {
          final prefix = working.substring(0, descQtyUnitMatch.start).trim();
          final rawQtyToken = working
              .substring(descQtyUnitMatch.start)
              .trim()
              .split(RegExp(r'\s+'))
              .first;
          final hasExplicitDecimalZeroQty =
              RegExp(r'^\d{1,2}[.,]00$').hasMatch(rawQtyToken);
          final parsedQty = int.tryParse(descQtyUnitMatch.group(1)!);
          final parsedUnit = Money.tryParse(
            _healOcrPriceToken(descQtyUnitMatch.group(2)!),
            currencyCode: currencyCode,
          );
          final mathClose = parsedUnit != null &&
              parsedQty != null &&
              (parsedUnit.cents * parsedQty - lineTotal.cents).abs() <= 2;
          // Accept either exact mathematical match OR explicit `X,00` decimal
          // quantity column right before a unit price whose product is within
          // 15% of `lineTotal` (heals 1-digit typos like 5,65->5,85).
          final approxDecimalQtyMatch = hasExplicitDecimalZeroQty &&
              parsedUnit != null &&
              parsedQty != null &&
              parsedUnit.isPositive &&
              (parsedUnit.cents * parsedQty - lineTotal.cents).abs() * 100 <=
                  lineTotal.cents * 15;
          if (prefix.isNotEmpty &&
              _hasLettersRegex.hasMatch(prefix) &&
              parsedQty != null &&
              parsedQty >= 1 &&
              parsedQty <= 99 &&
              parsedUnit != null &&
              parsedUnit.isPositive &&
              (mathClose || approxDecimalQtyMatch)) {
            extractedQty = parsedQty;
            extractedUnitPrice = parsedUnit;
            working = prefix;
            mathVerified = mathClose;
            matchedDescQtyUnit = true;
          }
        }

        if (!matchedDescQtyUnit) {
          // 4. Check trailing standalone unit price (`4 CAÑA 2,50` or 2-line
          //    Mercadona `0,42` sub-line paired with `pendingUnpricedName`).
          final unitMatch = _trailingBareUnitPriceRegex.firstMatch(working);
          if (unitMatch != null) {
            final prefix = working.substring(0, unitMatch.start).trim();
            final parsedUnit = Money.tryParse(
              _healOcrPriceToken(unitMatch.group(1)!),
              currencyCode: currencyCode,
            );
            if (parsedUnit != null &&
                !parsedUnit.isNegative &&
                (prefix.isNotEmpty || pendingUnpricedName != null)) {
              extractedUnitPrice = parsedUnit;
              working = prefix;
            }
          }
        }
      }
    }

    // 5. Check trailing `4x` / `x4` suffix (`CAÑA ESTRELLA 4x`).
    if (extractedQty == null && working.isNotEmpty) {
      final suffixQty = _trailingQtySuffixRegex.firstMatch(working);
      if (suffixQty != null) {
        final rawQ = suffixQty.group(1) ?? suffixQty.group(2);
        final parsedQty = int.tryParse(rawQ ?? '');
        final prefix = working.substring(0, suffixQty.start).trim();
        if (parsedQty != null &&
            parsedQty >= 1 &&
            parsedQty <= 99 &&
            prefix.isNotEmpty &&
            _hasLettersRegex.hasMatch(prefix)) {
          extractedQty = parsedQty;
          working = prefix;
        }
      }
    }

    // 6. Extract leading quantity from the left column (`4 CAÑA`, `4x CAÑA`,
    //    `2,00 CAÑA`, `x4 CAÑA`) while protecting brand numbers like `1906`.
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

    // 7. Pair two-line supermarket rows (`4 CERVEZA LATA` on line 1,
    //    `0,42  1,68` or `6 x 0,65  3,90` on line 2) OR wrapped 2-line dish
    //    names (`ZAMBURIÑAS A LA` + `PLANCHA 16,50`).
    if (cleanName.isEmpty || !_hasLettersRegex.hasMatch(cleanName)) {
      if (pendingUnpricedName != null && pendingUnpricedName.isNotEmpty) {
        var pendingText = pendingUnpricedName;
        final pendingBarcode = _leadingBarcodeRegex.firstMatch(pendingText);
        if (pendingBarcode != null) {
          pendingText = pendingBarcode.group(1)!.trim();
        }
        if (extractedQty == null) {
          final pendingQty = _extractLeadingQuantity(pendingText);
          if (pendingQty.quantity != null) {
            extractedQty = pendingQty.quantity;
            pendingText = pendingQty.remaining;
          }
        }
        cleanName = _cleanDescription(pendingText);
      } else {
        return null;
      }
    } else if (allowMultiLineNameJoin &&
        pendingUnpricedName != null &&
        pendingUnpricedName.isNotEmpty &&
        extractedQty == null &&
        cleanName.length <= 24) {
      // Wrapped dish name continuation (e.g. `ZAMBURIÑAS A LA` / `PLANCHA`).
      var pendingText = pendingUnpricedName;
      final pendingQty = _extractLeadingQuantity(pendingText);
      if (pendingQty.quantity != null) {
        extractedQty = pendingQty.quantity;
        pendingText = pendingQty.remaining;
      }
      cleanName = _cleanDescription('$pendingText $cleanName');
    }

    if (cleanName.isEmpty || !_hasLettersRegex.hasMatch(cleanName)) {
      return null;
    }

    // 8. Mathematical verification & quantity inference from unit price!
    if (extractedUnitPrice != null && extractedUnitPrice.isPositive) {
      if (extractedQty != null) {
        if ((extractedUnitPrice.cents * extractedQty - lineTotal.cents).abs() <=
            2) {
          mathVerified = true;
        }
      } else if (lineTotal.cents > extractedUnitPrice.cents &&
          lineTotal.cents % extractedUnitPrice.cents == 0) {
        final inferredQty = lineTotal.cents ~/ extractedUnitPrice.cents;
        if (inferredQty >= 2 && inferredQty <= 50) {
          extractedQty = inferredQty;
          mathVerified = true;
        }
      } else if (lineTotal.cents == extractedUnitPrice.cents) {
        mathVerified = true;
      }
    }

    return _ParsedLineItem(
      name: cleanName,
      quantity: extractedQty ?? 1,
      mathVerified: mathVerified,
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

  /// Strips trailing IVA% / tax code columns that appear AFTER the line total.
  String _stripTrailingTaxColumns(String input) {
    // Only strip trailing tax markers if there's still a numeric token before
    // them (so we don't accidentally strip `%` from `DTO. 10%`).
    final match = _trailingTaxColumnRegex.firstMatch(input);
    if (match == null) return input;
    final prefix = input.substring(0, match.start).trim();
    if (prefix.isEmpty || !RegExp(r'\d').hasMatch(prefix)) return input;
    // Check that prefix ends with something digit/currency-like before stripping.
    if (RegExp(r'[0-9OolIS€E-]$', caseSensitive: false).hasMatch(prefix)) {
      return prefix;
    }
    return input;
  }

  /// Heals common thermal-paper OCR confusions inside a single numeric price
  /// token (never applied to dish descriptions).
  String _healOcrPriceToken(String raw) {
    var token = raw
        .replaceAll('€', '')
        .replaceAll(RegExp('EUR', caseSensitive: false), '')
        .replaceAll(' ', '')
        .trim();

    // Handle trailing minus sign (e.g. `3,50-` -> `-3,50`).
    var negative = false;
    if (token.startsWith('-')) {
      negative = true;
      token = token.substring(1);
    } else if (token.startsWith('+')) {
      token = token.substring(1);
    }
    if (token.endsWith('-')) {
      negative = true;
      token = token.substring(0, token.length - 1);
    }

    // Replace OCR decimal punctuation confusions (`'`, `;`) with `,`.
    token = token.replaceAll("'", ',').replaceAll(';', ',');

    // Guard against purely alphabetic abbreviations (`S.L`, `O.SO`) being
    // misinterpreted as numbers: require real digits for at least half of all
    // alphanumeric characters in the candidate token.
    var realDigits = 0;
    var alphaNums = 0;
    for (var i = 0; i < token.length; i++) {
      final code = token.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        realDigits += 1;
        alphaNums += 1;
      } else if ((code >= 65 && code <= 90) || (code >= 97 && code <= 122)) {
        alphaNums += 1;
      }
    }
    if (realDigits == 0 || (alphaNums > 0 && realDigits * 2 < alphaNums)) {
      return '';
    }

    // Replace letter-for-digit OCR confusions inside the price token.
    final healed = StringBuffer();
    for (var i = 0; i < token.length; i++) {
      final ch = token[i];
      healed.write(
        switch (ch) {
          'O' || 'o' => '0',
          'l' || 'I' => '1',
          'S' || 's' => '5',
          _ => ch,
        },
      );
    }
    var result = healed.toString();

    // Pad single-decimal prices like `12,5` (from `12,5 €`) -> `12,50`.
    if (RegExp(r'^\d+[.,]\d$').hasMatch(result)) {
      result = '${result}0';
    }

    return negative ? '-$result' : result;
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
    final cleaned = _cleanSummaryLabel(normalizedLabel);
    if (cleaned.isEmpty) return false;

    // Recognize grand-total phrases that mention included VAT FIRST so
    // `TOTAL IVA INCLUIDO` / `TOTAL (IVA INCL.)` is never rejected by the
    // bare `TOTAL IVA` tax-line exclusion below.
    if (cleaned.contains('TOTAL') &&
        (cleaned.contains('IVA INCL') ||
            cleaned.contains('CON IVA') ||
            cleaned.contains('IVA INC'))) {
      return true;
    }

    if (_isSubtotalRow(cleaned)) return false;
    if (cleaned.contains('ARTICULO') ||
        cleaned.contains('ARTIGO') ||
        cleaned.contains('UNIDAD') ||
        cleaned.contains('UDS') ||
        cleaned.contains('LINEA') ||
        cleaned.contains('PRODUCTO') ||
        cleaned.contains('BASE') ||
        cleaned.contains('CAMBIO') ||
        cleaned.contains('TROCO') ||
        cleaned.contains('DESCUENTO') ||
        cleaned.contains('DESCONTO') ||
        cleaned.contains('DTO') ||
        cleaned.contains('CUOTA') ||
        cleaned.contains('IMPOSTO') ||
        cleaned == 'TOTAL IVA' ||
        cleaned.startsWith('TOTAL IVA ') ||
        cleaned == 'TOTAL TAX' ||
        cleaned == 'TOTAL VAT') {
      return false;
    }

    for (final exact in _totalExactLabels) {
      if (cleaned == exact || cleaned.startsWith('$exact ')) {
        return true;
      }
    }

    // Fuzzy OCR typo match for `TOTAL` (e.g. `T0TAL`, `TOTAI`, `IOTAL`,
    // `TOTA`, `TQTAL`, `TOTAL....`, `T O T A L`) without risking real dish
    // names like `TORTA` or `TOSTA` (both Levenshtein distance >= 2).
    final words = cleaned.split(' ');
    if (words.isNotEmpty && words.length <= 4) {
      final first = words.first;
      if (_isFuzzyTotalWord(first)) {
        return true;
      }
      if (words.length <= 3 && _isFuzzyTotalWord(words.last)) {
        return true;
      }
    }
    return false;
  }

  /// Cleans punctuation, collapses double-width thermal spacing (`T O T A L`
  /// -> `TOTAL`), and heals OCR digit-for-letter confusions (`T0TAL` ->
  /// `TOTAL`, `SUBT0TAL` -> `SUBTOTAL`) for summary/total keyword detection.
  String _cleanSummaryLabel(String normalizedLabel) {
    final collapsedSpacing = normalizedLabel.replaceAllMapped(
      RegExp(r'\b(?:[A-Z0-9] ){2,}[A-Z0-9]\b'),
      (m) => m.group(0)!.replaceAll(' ', ''),
    );
    final stripped = collapsedSpacing
        .replaceAll(RegExp('[^A-Z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (stripped.isEmpty) return '';

    final words = stripped.split(' ');
    final healedWords = <String>[];
    for (final word in words) {
      healedWords.add(_healSummaryWord(word));
    }
    return healedWords.join(' ');
  }

  String _healSummaryWord(String word) {
    if (word.length < 4) return word;
    var letterCount = 0;
    for (var i = 0; i < word.length; i++) {
      final c = word.codeUnitAt(i);
      if (c >= 65 && c <= 90) letterCount += 1;
    }
    if (letterCount < 2) return word;

    final buf = StringBuffer();
    for (var i = 0; i < word.length; i++) {
      final ch = word[i];
      buf.write(
        switch (ch) {
          '0' => 'O',
          '1' => 'L',
          '4' => 'A',
          '5' => 'S',
          '7' => 'T',
          '8' => 'B',
          _ => ch,
        },
      );
    }
    return buf.toString();
  }

  bool _isFuzzyTotalWord(String word) {
    if (word == 'TOTAL') return true;
    if (word.length < 4 || word.length > 6) return false;
    if (!(word.startsWith('TOT') || word.endsWith('TAL') || word == 'TOTA')) {
      return false;
    }
    return _levenshteinDistance(word, 'TOTAL') <= 1;
  }

  int _levenshteinDistance(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    var prev = List<int>.generate(b.length + 1, (i) => i);
    var curr = List<int>.filled(b.length + 1, 0);

    for (var i = 0; i < a.length; i++) {
      curr[0] = i + 1;
      for (var j = 0; j < b.length; j++) {
        final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
        curr[j + 1] = math.min(
          math.min(curr[j] + 1, prev[j + 1] + 1),
          prev[j] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }

  bool _hasSummaryOrPaymentCue(String itemName, String rawLabel) {
    final cleaned = _cleanSummaryLabel(
      _normalizeForMatching('$rawLabel $itemName'),
    );
    if (cleaned.isEmpty) return false;
    final tokens = cleaned.split(' ');
    for (final token in tokens) {
      if (_summaryCueTokens.contains(token) || _isFuzzyTotalWord(token)) {
        return true;
      }
    }
    return false;
  }

  /// Mathematical post-parse reconciler: guarantees that an undetected TOTAL,
  /// SUBTOTAL, or payment echo line whose amount equals the sum of preceding
  /// dishes is promoted to [reportedTotal] and NEVER kept as a bill item.
  ({List<BillItem> items, Money? reportedTotal}) _reconcileParsedCandidates({
    required List<_CandidateParsedItem> candidates,
    required Money? reportedTotal,
    required int detectedDiscountCents,
    required double medianHeight,
  }) {
    final working = List<_CandidateParsedItem>.of(candidates);
    var resolvedTotal = reportedTotal;

    int sumCentsOf(List<_CandidateParsedItem> list) {
      var sum = 0;
      for (final c in list) {
        sum += c.item.totalPrice.cents;
      }
      return sum;
    }

    // 0. If already reconciled to the exact cent against a detected total,
    //    keep all dishes untouched.
    if (resolvedTotal != null &&
        (sumCentsOf(working) - detectedDiscountCents) == resolvedTotal.cents) {
      return (
        items: working.map((c) => c.item).toList(),
        reportedTotal: resolvedTotal,
      );
    }

    // 1. Duplicate total / card-payment echo right at the end (e.g. `CONTA`
    //    or `MULTIBANCO` matching `reportedTotal`).
    if (resolvedTotal != null && working.length >= 2) {
      final lastCents = working.last.item.totalPrice.cents;
      final sumWithoutLast =
          sumCentsOf(working) - lastCents - detectedDiscountCents;
      if (lastCents == resolvedTotal.cents &&
          sumWithoutLast == resolvedTotal.cents) {
        working.removeLast();
        return (
          items: working.map((c) => c.item).toList(),
          reportedTotal: resolvedTotal,
        );
      }
    }

    // 2. Prefix-Sum Proof: find a line `k` whose price equals the exact sum
    //    of all preceding dishes `0..k-1` (net or gross), catching any garbled
    //    or foreign-language TOTAL line and stripping post-total tender/change.
    if (working.length >= 2) {
      var prefixSum = 0;
      final prefixSums = <int>[];
      for (final c in working) {
        prefixSums.add(prefixSum);
        prefixSum += c.item.totalPrice.cents;
      }

      for (var k = working.length - 1; k >= 1; k--) {
        final cand = working[k];
        final candCents = cand.item.totalPrice.cents;
        final grossBefore = prefixSums[k];
        final netBefore = grossBefore - detectedDiscountCents;
        final matchesPrefix =
            candCents == netBefore || candCents == grossBefore;
        if (!matchesPrefix) continue;

        final isProminent = cand.rowHeight >= medianHeight * 1.15;
        final isLast = k == working.length - 1;

        var trailingLooksLikePayment = true;
        for (var t = k + 1; t < working.length; t++) {
          final tail = working[t];
          final tailCents = tail.item.totalPrice.cents;
          final isEcho = tailCents == candCents;
          final isTenderWithChange = t + 1 < working.length &&
              tailCents >= candCents &&
              (tailCents - candCents) == working[t + 1].item.totalPrice.cents;
          final isChangeAfterTender = t > k + 1 &&
              working[t - 1].item.totalPrice.cents >= candCents &&
              (working[t - 1].item.totalPrice.cents - candCents) == tailCents;
          if (!isEcho &&
              !isTenderWithChange &&
              !isChangeAfterTender &&
              !tail.hasSummaryCue) {
            trailingLooksLikePayment = false;
            break;
          }
        }

        final shouldTruncate = k >= 2
            ? (resolvedTotal == null &&
                    (isLast ||
                        trailingLooksLikePayment ||
                        cand.hasSummaryCue ||
                        isProminent)) ||
                (resolvedTotal != null && candCents == resolvedTotal.cents)
            : (resolvedTotal == null &&
                isLast &&
                (cand.hasSummaryCue || isProminent));

        if (shouldTruncate) {
          resolvedTotal ??= cand.item.totalPrice;
          return (
            items: working.sublist(0, k).map((c) => c.item).toList(),
            reportedTotal: resolvedTotal,
          );
        }
      }
    }

    // 3. Exact Single-Item Discrepancy Pruner: if `reportedTotal` is known and
    //    parsed items overshoot by the EXACT price of a single summary/subtotal
    //    row still stuck inside `working`, remove that single spurious row!
    if (resolvedTotal != null && working.length >= 2) {
      final excessCents =
          (sumCentsOf(working) - detectedDiscountCents) - resolvedTotal.cents;
      if (excessCents > 0) {
        var runningPrefix = 0;
        final prefixes = <int>[];
        for (final c in working) {
          prefixes.add(runningPrefix);
          runningPrefix += c.item.totalPrice.cents;
        }
        for (var k = working.length - 1; k >= 0; k--) {
          final cand = working[k];
          if (cand.item.totalPrice.cents != excessCents) continue;
          final equalsPrefix = k >= 2 &&
              (excessCents == prefixes[k] ||
                  excessCents == (prefixes[k] - detectedDiscountCents));
          if (cand.hasSummaryCue ||
              cand.rowHeight >= medianHeight * 1.15 ||
              excessCents == resolvedTotal.cents ||
              equalsPrefix) {
            working.removeAt(k);
            break;
          }
        }
      }
    }

    return (
      items: working.map((c) => c.item).toList(),
      reportedTotal: resolvedTotal,
    );
  }

  bool _isSubtotalRow(String normalizedLabel) {
    final cleaned = _cleanSummaryLabel(normalizedLabel);
    for (final keyword in _subtotalKeywords) {
      if (normalizedLabel.contains(keyword) || cleaned.contains(keyword)) {
        return true;
      }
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

  bool _isBoilerplateMetadataRow(String rawText, String normalizedFull) {
    if (_dateOrTimeRegex.hasMatch(rawText)) return true;
    if (_tableOrTicketNumberRegex.hasMatch(normalizedFull)) return true;
    if (_postalCodeRegex.hasMatch(normalizedFull)) return true;
    if (normalizedFull.startsWith('C/')) return true;

    for (final keyword in _boilerplateKeywords) {
      if (normalizedFull.contains(keyword)) return true;
    }
    return false;
  }

  bool _looksLikeMerchantName(String rawText, String normalizedFull) {
    if (rawText.trim().length < 3) return false;
    if (!_hasLettersRegex.hasMatch(rawText)) return false;
    if (_isBoilerplateMetadataRow(rawText, normalizedFull)) return false;
    if (_sectionDividerLabels.contains(normalizedFull)) return false;
    return true;
  }

  bool _looksLikePendingItemName(String rawText, String normalizedFull) {
    if (rawText.trim().length < 2) return false;
    if (!_hasLettersRegex.hasMatch(rawText)) return false;
    if (_isBoilerplateMetadataRow(rawText, normalizedFull)) return false;
    if (_sectionDividerLabels.contains(normalizedFull)) return false;
    for (final keyword in _nonItemSummaryKeywords) {
      if (normalizedFull.contains(keyword)) return false;
    }
    return true;
  }

  String _normalizeOcrDecimalSpaces(String input) {
    return input.replaceAllMapped(
      _ocrDecimalSpaceRegex,
      (m) => '${m.group(1)},${m.group(3)}',
    );
  }

  String _cleanDescription(String input) {
    return input
        .replaceAll(
          RegExp(
            r'\s+(?:IVA\s*)?\(?(?:4|6|10|13|21|23)(?:[.,]0+)?\s*%\)?$',
            caseSensitive: false,
          ),
          '',
        )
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

final class _ParseHypothesis {
  const _ParseHypothesis({
    required this.receipt,
    required this.score,
    required this.orphanPriceRows,
  });

  final ParsedReceipt receipt;
  final int score;
  final int orphanPriceRows;
}

final class _ProjectedBlock {
  const _ProjectedBlock({
    required this.block,
    required this.rx,
    required this.ry,
    required this.rLeft,
    required this.rRight,
    required this.height,
  });

  final RawTextBlock block;
  final double rx;
  final double ry;
  final double rLeft;
  final double rRight;
  final double height;

  bool overlapsHorizontally(_ProjectedBlock other) {
    final overlap =
        math.min(rRight, other.rRight) - math.max(rLeft, other.rLeft);
    if (overlap <= 0) return false;
    final minWidth = math.min(rRight - rLeft, other.rRight - other.rLeft);
    if (minWidth <= 0) return false;
    return (overlap / minWidth) >= 0.30;
  }
}

final class _VisualRow {
  _VisualRow(_ProjectedBlock first)
      : blocks = [first],
        _sumY = first.ry,
        _sumHeight = first.height;

  final List<_ProjectedBlock> blocks;
  double _sumY;
  double _sumHeight;

  double get anchorY => _sumY / blocks.length;

  double get averageHeight =>
      _sumHeight > 0 ? _sumHeight / blocks.length : 20.0;

  void add(_ProjectedBlock block) {
    blocks.add(block);
    _sumY += block.ry;
    _sumHeight += block.height;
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
    required this.mathVerified,
  });

  final String name;
  final int quantity;
  final bool mathVerified;
}

final class _CandidateParsedItem {
  const _CandidateParsedItem({
    required this.item,
    required this.rawLabel,
    required this.rowHeight,
    required this.hasSummaryCue,
  });

  final BillItem item;
  final String rawLabel;
  final double rowHeight;
  final bool hasSummaryCue;
}
