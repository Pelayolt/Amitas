/**
 * Pure integer-cent monetary arithmetic for A Mitas guest micro-web.
 * Mirrors lib/core/money/money.dart (zero floating-point drift).
 */

const BASIS_POINTS_100 = 10000n;

const CURRENCY_SYMBOLS = {
  EUR: '€',
  USD: '$',
  GBP: '£',
};

/**
 * Formats integer cents in Spanish European notation (e.g. 123450 -> "1.234,50 €").
 * @param {number} cents
 * @param {string} [currencyCode='EUR']
 * @returns {string}
 */
export function formatCents(cents, currencyCode = 'EUR') {
  const safeCents = Math.trunc(cents);
  const sign = safeCents < 0 ? '-' : '';
  const abs = Math.abs(safeCents);
  const whole = String(Math.floor(abs / 100));
  const frac = String(abs % 100).padStart(2, '0');
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, '.');
  const symbol = CURRENCY_SYMBOLS[currencyCode] ?? currencyCode;
  return `${sign}${grouped},${frac} ${symbol}`;
}

/**
 * Computes percentage using integer basis points (100 bps = 1 %) with half-up
 * integer rounding via BigInt, matching Dart Money.percentageByBasisPoints.
 * @param {number} cents
 * @param {number} basisPoints
 * @returns {number}
 */
export function percentageByBasisPoints(cents, basisPoints) {
  if (cents === 0 || basisPoints === 0) return 0;
  const sign = (cents < 0 ? -1 : 1) * (basisPoints < 0 ? -1 : 1);
  const absCents = BigInt(Math.abs(Math.trunc(cents)));
  const absBps = BigInt(Math.abs(Math.trunc(basisPoints)));
  const result = (absCents * absBps + BASIS_POINTS_100 / 2n) / BASIS_POINTS_100;
  return sign * Number(result);
}

/**
 * Computes exact integer cents for a rational fraction `numerator / denominator`
 * of `totalCents` using Hamilton's Largest Remainder tie-breaking (identical
 * to Dart Money.splitByWeights([numerator, denominator - numerator])).
 * @param {number} totalCents
 * @param {number} numerator
 * @param {number} denominator
 * @returns {number}
 */
export function fractionOfCents(totalCents, numerator, denominator) {
  if (totalCents === 0 || numerator <= 0 || denominator <= 0) return 0;
  if (numerator >= denominator) return Math.trunc(totalCents);

  const sign = totalCents < 0 ? -1 : 1;
  const absTotal = BigInt(Math.abs(Math.trunc(totalCents)));
  const num = BigInt(Math.trunc(numerator));
  const den = BigInt(Math.trunc(denominator));
  const other = den - num;

  const qSelf = (absTotal * num) / den;
  const rSelf = (absTotal * num) % den;
  const qOther = (absTotal * other) / den;
  const rOther = (absTotal * other) % den;

  const leftover = absTotal - (qSelf + qOther);
  const bonus = leftover > 0n && rSelf >= rOther ? 1n : 0n;
  return sign * Number(qSelf + bonus);
}

/**
 * Resolves a bill-level adjustment (`['p', bps]` or `['f', cents]`) relative
 * to `baseCents`.
 * @param {['p'|'f', number] | null | undefined} adjustment
 * @param {number} baseCents
 * @param {'tip'|'discount'} kind
 * @returns {number}
 */
export function resolveAdjustmentCents(adjustment, baseCents, kind) {
  if (!adjustment) return 0;
  const [type, value] = adjustment;
  const magnitude =
    type === 'p' ? percentageByBasisPoints(baseCents, value) : Math.trunc(value);
  return kind === 'discount' ? -magnitude : magnitude;
}

/**
 * Calculates the guest's exact personal share (subtotal, proportional discount,
 * proportional tip, and final total) in stateless mode.
 *
 * Selection shape per itemId:
 * - `{ mode: 'fraction', numerator: 1, denominator: 3 }`
 * - `{ mode: 'units', units: 2 }`
 *
 * @param {object} bill
 * @param {Record<string, object>} selections
 */
export function calculateGuestTotals(bill, selections) {
  let billItemsSubtotalCents = 0;
  let guestItemsSubtotalCents = 0;
  const selectedLines = [];

  for (const item of bill.items) {
    billItemsSubtotalCents += item.cents;
    const sel = selections[item.id];
    if (!sel) continue;

    let numerator = 0;
    let denominator = 1;
    let labelSuffix = '';

    if (sel.mode === 'units') {
      const units = Math.max(0, Math.min(item.qty, Math.trunc(sel.units || 0)));
      if (units <= 0) continue;
      numerator = units;
      denominator = item.qty;
      labelSuffix = item.qty > 1 ? ` (${units}/${item.qty} uds.)` : '';
    } else {
      const den = Math.max(1, Math.min(30, Math.trunc(sel.denominator || 1)));
      const num = Math.max(0, Math.min(den, Math.trunc(sel.numerator || 1)));
      if (num <= 0) continue;
      numerator = num;
      denominator = den;
      labelSuffix = den > 1 ? ` (${num}/${den})` : '';
    }

    const amountCents = fractionOfCents(item.cents, numerator, denominator);
    guestItemsSubtotalCents += amountCents;
    selectedLines.push({
      itemId: item.id,
      name: item.name,
      numerator,
      denominator,
      labelSuffix,
      amountCents,
    });
  }

  const billDiscountCents = resolveAdjustmentCents(
    bill.discount,
    billItemsSubtotalCents,
    'discount',
  );
  const tipBaseCents = bill.tipAfterDiscount
    ? billItemsSubtotalCents + billDiscountCents
    : billItemsSubtotalCents;
  const billTipCents = resolveAdjustmentCents(bill.tip, tipBaseCents, 'tip');
  const billGrandTotalCents =
    billItemsSubtotalCents + billDiscountCents + billTipCents;

  const guestDiscountCents =
    billItemsSubtotalCents > 0 && guestItemsSubtotalCents > 0
      ? fractionOfCents(
          billDiscountCents,
          guestItemsSubtotalCents,
          billItemsSubtotalCents,
        )
      : 0;

  const guestTipCents =
    billItemsSubtotalCents > 0 && guestItemsSubtotalCents > 0
      ? fractionOfCents(
          billTipCents,
          guestItemsSubtotalCents,
          billItemsSubtotalCents,
        )
      : 0;

  const guestTotalCents =
    guestItemsSubtotalCents + guestDiscountCents + guestTipCents;

  return {
    billItemsSubtotalCents,
    billDiscountCents,
    billTipCents,
    billGrandTotalCents,
    guestItemsSubtotalCents,
    guestDiscountCents,
    guestTipCents,
    guestTotalCents,
    selectedLines,
  };
}

/**
 * Formats a clean Spanish WhatsApp message with the guest's itemized share.
 * @param {{ bill: object, guestName: string, totals: object }} params
 * @returns {string}
 */
export function buildGuestWhatsAppMessage({ bill, guestName, totals }) {
  const name = (guestName || 'Invitado').trim() || 'Invitado';
  const currency = bill.currencyCode || 'EUR';
  const lines = [
    `🙋 *Mi parte en ${bill.title}* (${name}):`,
    '',
  ];

  for (const line of totals.selectedLines) {
    lines.push(
      `• ${line.name}${line.labelSuffix}: ${formatCents(line.amountCents, currency)}`,
    );
  }

  if (totals.guestDiscountCents !== 0) {
    lines.push(
      `• Descuento proporcional: ${formatCents(totals.guestDiscountCents, currency)}`,
    );
  }
  if (totals.guestTipCents !== 0) {
    lines.push(
      `• Propina proporcional: +${formatCents(totals.guestTipCents, currency)}`,
    );
  }

  lines.push(
    '',
    `*TOTAL A PAGAR: ${formatCents(totals.guestTotalCents, currency)}*`,
    '',
    'Calculado al céntimo con *A Mitas*',
  );

  return lines.join('\n');
}
