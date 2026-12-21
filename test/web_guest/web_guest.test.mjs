import assert from 'node:assert/strict';
import test from 'node:test';

import {
  compressPayload,
  decompressPayload,
  parseInviteHash,
} from '../../web_guest/codec.js';
import {
  buildGuestWhatsAppMessage,
  calculateGuestTotals,
  formatCents,
  fractionOfCents,
  percentageByBasisPoints,
} from '../../web_guest/money.js';
import {
  generateClientId,
  loadRoomSession,
  purgeExpiredRooms,
  saveRoomSession,
} from '../../web_guest/storage.js';

function createMemoryStorage() {
  const map = new Map();
  return {
    get length() {
      return map.size;
    },
    key(index) {
      return Array.from(map.keys())[index] ?? null;
    },
    getItem(key) {
      return map.has(key) ? map.get(key) : null;
    },
    setItem(key, value) {
      map.set(key, String(value));
    },
    removeItem(key) {
      map.delete(key);
    },
  };
}

test('money.js formats Spanish euros and performs exact BigInt cent math', () => {
  assert.equal(formatCents(0), '0,00 €');
  assert.equal(formatCents(1250), '12,50 €');
  assert.equal(formatCents(-305), '-3,05 €');
  assert.equal(formatCents(123450), '1.234,50 €');

  assert.equal(percentageByBasisPoints(1000, 1000), 100);
  assert.equal(percentageByBasisPoints(335, 1000), 34);
  assert.equal(percentageByBasisPoints(333, 1000), 33);

  // 1/3 and 2/3 of 1000 cents via Hamilton largest remainder
  assert.equal(fractionOfCents(1000, 1, 3), 333);
  assert.equal(fractionOfCents(1000, 2, 3), 667);
  assert.equal(fractionOfCents(1000, 1, 2), 500);
  assert.equal(fractionOfCents(101, 1, 2), 51);
});

test('money.js calculates guest totals with 1/N fractions, units, discount & tip', () => {
  const bill = {
    title: 'Pulpería O Faro',
    currencyCode: 'EUR',
    items: [
      { id: 'i_1', name: 'Pulpo á feira', cents: 1950, qty: 1, mode: 'shared' },
      { id: 'i_2', name: 'Caña Estrella', cents: 1000, qty: 4, mode: 'perUnit' },
      { id: 'i_3', name: 'Pan', cents: 1050, qty: 1, mode: 'shared' },
    ],
    discount: ['f', 400], // -4,00 € on 40,00 € -> -10 %
    tip: ['p', 1000], // +10 % on 36,00 € -> +3,60 €
    tipAfterDiscount: true,
  };

  // Guest claims 1/3 Pulpo (650) + 2/4 Cañas (500) + 1/3 Pan (350) = 1500 cents
  // Out of 4000 cents (37.5 %):
  // Discount: 37.5 % of -400 = -150
  // Tip: 37.5 % of +360 = +135
  // Final total: 1500 - 150 + 135 = 1485 cents (14,85 €)
  const totals = calculateGuestTotals(bill, {
    i_1: { mode: 'fraction', numerator: 1, denominator: 3 },
    i_2: { mode: 'units', units: 2 },
    i_3: { mode: 'fraction', numerator: 1, denominator: 3 },
  });

  assert.equal(totals.billItemsSubtotalCents, 4000);
  assert.equal(totals.billDiscountCents, -400);
  assert.equal(totals.billTipCents, 360);
  assert.equal(totals.guestItemsSubtotalCents, 1500);
  assert.equal(totals.guestDiscountCents, -150);
  assert.equal(totals.guestTipCents, 135);
  assert.equal(totals.guestTotalCents, 1485);

  const msg = buildGuestWhatsAppMessage({ bill, guestName: 'Ana', totals });
  assert.match(msg, /\*Mi parte en Pulpería O Faro\* \(Ana\):/);
  assert.match(msg, /Pulpo á feira \(1\/3\): 6,50 €/);
  assert.match(msg, /Caña Estrella \(2\/4 uds\.\): 5,00 €/);
  assert.match(msg, /\*TOTAL A PAGAR: 14,85 €\*/);
});

test('codec.js round-trips GZip + Base64URL and parses #room&key&data hashes', async () => {
  const compact = {
    v: 1,
    t: 'Brasería La Estrella',
    c: 'EUR',
    i: [
      ['i_1', 'Entrecot', 2200, 1, 0],
      ['i_2', 'Copa Rioja', 700, 2, 1],
    ],
    d: ['f', 350],
    p: ['p', 500],
  };

  const encoded = await compressPayload(JSON.stringify(compact));
  assert.equal(encoded.includes('='), false);
  const inflated = await decompressPayload(encoded);
  assert.deepEqual(JSON.parse(inflated), compact);

  const parsed = await parseInviteHash(`#room=abc123&key=k_xyz&data=${encoded}`);
  assert.equal(parsed.roomId, 'abc123');
  assert.equal(parsed.secretKey, 'k_xyz');
  assert.equal(parsed.bill.title, 'Brasería La Estrella');
  assert.equal(parsed.bill.items[1].mode, 'perUnit');
  assert.equal(parsed.bill.items[1].qty, 2);
});

test('storage.js persists room sessions and purges rooms older than 24 hours', () => {
  const storage = createMemoryStorage();
  const now = 1_700_000_000_000;
  const freshId = generateClientId();
  assert.match(
    freshId,
    /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i,
  );

  saveRoomSession(
    'room_old',
    {
      clientId: generateClientId(),
      name: 'Viejo',
      colorIndex: 1,
      selections: {},
      pendingActions: [],
      createdAt: now - 25 * 60 * 60 * 1000,
    },
    storage,
  );
  saveRoomSession(
    'room_fresh',
    {
      clientId: freshId,
      name: 'Ana',
      colorIndex: 2,
      selections: { i_1: { mode: 'fraction', numerator: 1, denominator: 2 } },
      pendingActions: [],
      createdAt: now - 2 * 60 * 60 * 1000,
    },
    storage,
  );
  storage.setItem('unrelated_key', 'keep-me');

  const purgedCount = purgeExpiredRooms(storage, now);
  assert.equal(purgedCount, 1);
  assert.equal(loadRoomSession('room_old', storage), null);
  assert.equal(storage.getItem('unrelated_key'), 'keep-me');

  const loaded = loadRoomSession('room_fresh', storage);
  assert.equal(loaded.clientId, freshId);
  assert.equal(loaded.name, 'Ana');
  assert.deepEqual(loaded.selections.i_1, {
    mode: 'fraction',
    numerator: 1,
    denominator: 2,
  });
});
