import { compressPayload, parseInviteHash } from './codec.js';
import {
  buildGuestWhatsAppMessage,
  calculateGuestTotals,
  formatCents,
  fractionOfCents,
  resolveAdjustmentCents,
} from './money.js';
import { GuestP2pClient } from './p2p_client.js';
import {
  generateClientId,
  loadRoomSession,
  purgeExpiredRooms,
  saveRoomSession,
} from './storage.js';

const AVATAR_COLORS = [
  '#D95D39',
  '#2B6CB0',
  '#2F855A',
  '#805AD5',
  '#D69E2E',
  '#C53030',
  '#00838F',
  '#B83280',
  '#4A5568',
  '#6B46C1',
];

const DEMO_COMPACT_BILL = {
  v: 1,
  t: 'Pulpería O Faro',
  c: 'EUR',
  i: [
    ['i_1', 'Pulpo á feira', 1950, 1, 0],
    ['i_2', 'Caña Estrella', 1000, 4, 1],
    ['i_3', '1906 Reserva', 640, 2, 1],
    ['i_4', 'Agua mineral 1,5L', 220, 1, 0],
    ['i_5', 'Pan y servicio', 150, 1, 0],
  ],
  p: ['p', 1000],
};

const state = {
  roomId: null,
  secretKey: null,
  bill: null,
  session: null,
  isFreshBrowserSession: false,
  p2pClient: null,
  p2pStatus: 'local_fallback', // 'connecting' | 'live' | 'reconnecting' | 'local_fallback'
  yourPublicId: null,
  liveSyncBill: null, // Authoritative bill synced from Host via STATE_SYNC
  optimisticOverrides: {}, // itemId -> { selected, shares } while pending Host ACK
  isLocked: false,
};

const rootEl = document.getElementById('app-root');
const titleEl = document.getElementById('bill-title');
const subtitleEl = document.getElementById('bill-subtitle');
const statusPillEl = document.getElementById('connection-pill');
const bottomBarEl = document.getElementById('bottom-bar');
const summaryTotalEl = document.getElementById('summary-total');
const summaryBreakdownEl = document.getElementById('summary-breakdown');
const whatsappBtn = document.getElementById('btn-whatsapp');
const copyBtn = document.getElementById('btn-copy');
const toastEl = document.getElementById('toast');

let toastTimer = null;

function showToast(message) {
  toastEl.textContent = message;
  toastEl.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    toastEl.classList.add('hidden');
  }, 2600);
}

function getInitials(name) {
  const words = (name || '')
    .trim()
    .split(/\s+/)
    .filter(Boolean);
  if (words.length === 0) return '?';
  if (words.length === 1) return Array.from(words[0])[0].toUpperCase();
  return (Array.from(words[0])[0] + Array.from(words[1])[0]).toUpperCase();
}

function escapeHtml(text) {
  return String(text)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function persistSession() {
  if (!state.roomId || !state.session) return;
  saveRoomSession(state.roomId, state.session);
}

function isCollaborativeMode() {
  return Boolean(state.liveSyncBill);
}

function updateStatusPill() {
  statusPillEl.className = 'status-pill';
  statusPillEl.title = '';
  if (state.p2pStatus === 'live') {
    statusPillEl.textContent = 'En directo · P2P';
  } else if (state.p2pStatus === 'reconnecting') {
    statusPillEl.classList.add('is-local', 'is-clickable');
    statusPillEl.textContent = 'Esperando al anfitrión ↻';
    statusPillEl.title = 'Toca para reintentar conexión ahora';
  } else if (state.p2pStatus === 'connecting') {
    statusPillEl.classList.add('is-connecting');
    statusPillEl.textContent = 'Conectando mesa...';
  } else if (state.secretKey) {
    statusPillEl.classList.add('is-local', 'is-clickable');
    statusPillEl.textContent = 'Modo local · Conectar ↻';
    statusPillEl.title = 'Toca para reconectar con la mesa en directo';
  } else {
    statusPillEl.classList.add('is-local');
    statusPillEl.textContent = 'Modo local';
  }
}

/**
 * Computes effective live claims merging authoritative Host claims with local
 * optimistic overrides queued in `pendingActions` so UI never freezes.
 */
function getEffectiveLiveClaims() {
  const sync = state.liveSyncBill;
  if (!sync) return [];
  const myId = state.yourPublicId;
  const merged = sync.claims.filter(
    (c) => !(c.publicId === myId && state.optimisticOverrides[c.itemId]),
  );
  if (myId) {
    for (const [itemId, ov] of Object.entries(state.optimisticOverrides)) {
      if (ov.selected && ov.shares > 0) {
        merged.push({ itemId, publicId: myId, shares: ov.shares });
      }
    }
  }
  return merged;
}

/**
 * Computes both table-wide unassigned balance and this guest's exact live
 * share in collaborative P2P mode using pure integer cents.
 */
function computeLiveSummary() {
  const sync = state.liveSyncBill;
  const claims = getEffectiveLiveClaims();
  const myId = state.yourPublicId;
  const billItemsSubtotalCents = sync.items.reduce((s, i) => s + i.cents, 0);

  let myItemsSubtotalCents = 0;
  let unassignedItemsSubtotalCents = 0;
  let unassignedItemsCount = 0;
  const selectedLines = [];
  const itemClaimsMap = new Map();

  for (const item of sync.items) {
    const itemClaims = claims.filter((c) => c.itemId === item.id);
    itemClaimsMap.set(item.id, itemClaims);

    const claimedShares = itemClaims.reduce((s, c) => s + c.shares, 0);
    const isPerUnit = item.mode === 'perUnit' && item.qty > 1;
    const denominator = isPerUnit ? item.qty : claimedShares;
    const remainingUnits = isPerUnit
      ? Math.max(0, item.qty - claimedShares)
      : claimedShares === 0
        ? 1
        : 0;

    if (claimedShares === 0) {
      unassignedItemsSubtotalCents += item.cents;
      if (item.cents > 0) unassignedItemsCount += 1;
      continue;
    }

    if (isPerUnit && remainingUnits > 0) {
      const unassignedItemCents = fractionOfCents(
        item.cents,
        remainingUnits,
        item.qty,
      );
      unassignedItemsSubtotalCents += unassignedItemCents;
      if (unassignedItemCents > 0) unassignedItemsCount += 1;
    }

    const myClaim = itemClaims.find((c) => c.publicId === myId);
    if (myClaim && denominator > 0) {
      const amountCents = fractionOfCents(
        item.cents,
        myClaim.shares,
        denominator,
      );
      myItemsSubtotalCents += amountCents;
      selectedLines.push({
        itemId: item.id,
        name: item.name,
        numerator: myClaim.shares,
        denominator,
        labelSuffix:
          denominator > 1
            ? isPerUnit
              ? ` (${myClaim.shares}/${denominator} uds.)`
              : ` (${myClaim.shares}/${denominator})`
            : '',
        amountCents,
      });
    }
  }

  const billDiscountCents = resolveAdjustmentCents(
    sync.discount,
    billItemsSubtotalCents,
    'discount',
  );
  const tipBaseCents = sync.tipAfterDiscount
    ? billItemsSubtotalCents + billDiscountCents
    : billItemsSubtotalCents;
  const billTipCents = resolveAdjustmentCents(sync.tip, tipBaseCents, 'tip');
  const billGrandTotalCents =
    billItemsSubtotalCents + billDiscountCents + billTipCents;

  const guestDiscountCents =
    billItemsSubtotalCents > 0 && myItemsSubtotalCents > 0
      ? fractionOfCents(
          billDiscountCents,
          myItemsSubtotalCents,
          billItemsSubtotalCents,
        )
      : 0;
  const guestTipCents =
    billItemsSubtotalCents > 0 && myItemsSubtotalCents > 0
      ? fractionOfCents(
          billTipCents,
          myItemsSubtotalCents,
          billItemsSubtotalCents,
        )
      : 0;
  const guestTotalCents =
    myItemsSubtotalCents + guestDiscountCents + guestTipCents;

  const unassignedDiscountCents =
    billItemsSubtotalCents > 0 && unassignedItemsSubtotalCents > 0
      ? fractionOfCents(
          billDiscountCents,
          unassignedItemsSubtotalCents,
          billItemsSubtotalCents,
        )
      : 0;
  const unassignedTipCents =
    billItemsSubtotalCents > 0 && unassignedItemsSubtotalCents > 0
      ? fractionOfCents(
          billTipCents,
          unassignedItemsSubtotalCents,
          billItemsSubtotalCents,
        )
      : 0;
  const unassignedTotalCents =
    unassignedItemsSubtotalCents + unassignedDiscountCents + unassignedTipCents;

  return {
    billItemsSubtotalCents,
    billDiscountCents,
    billTipCents,
    billGrandTotalCents,
    guestItemsSubtotalCents: myItemsSubtotalCents,
    guestDiscountCents,
    guestTipCents,
    guestTotalCents,
    unassignedTotalCents,
    unassignedItemsCount,
    isFullyAssigned: unassignedTotalCents === 0 && unassignedItemsCount === 0,
    selectedLines,
    itemClaimsMap,
  };
}

function renderEmptyState(errorMessage = null) {
  titleEl.textContent = 'A Mitas';
  subtitleEl.textContent = 'Divide cuentas al céntimo · 0 € servidor';
  statusPillEl.className = 'status-pill is-local';
  statusPillEl.textContent = 'Sin sala';
  bottomBarEl.classList.add('hidden');

  rootEl.innerHTML = `
    <section class="card empty-hero">
      <div style="font-size: 2.5rem;">🧾</div>
      <h2>${errorMessage ? 'Enlace incompleto o dañado' : 'Escanea el QR de la mesa'}</h2>
      <p>
        ${
          errorMessage
            ? escapeHtml(errorMessage)
            : 'Abre el enlace o código QR compartido desde la app A Mitas para ver todos los platos al instante sin instalar nada.'
        }
      </p>
      <button id="btn-load-demo" class="btn btn-brand" type="button" style="width: 100%;">
        Probar con ticket de ejemplo
      </button>
    </section>
  `;

  document
    .getElementById('btn-load-demo')
    ?.addEventListener('click', async () => {
      const encoded = await compressPayload(JSON.stringify(DEMO_COMPACT_BILL));
      window.location.hash = `room=demo_faro&key=&data=${encoded}`;
    });
}

function renderView() {
  updateStatusPill();
  if (!state.bill || !state.session) return;

  const activeBill = state.liveSyncBill || state.bill;
  const currency = activeBill.currencyCode || 'EUR';
  const live = isCollaborativeMode();
  const totals = live
    ? computeLiveSummary()
    : calculateGuestTotals(state.bill, state.session.selections);

  const session = state.session;
  const avatarColor =
    AVATAR_COLORS[Math.abs(session.colorIndex) % AVATAR_COLORS.length];

  titleEl.textContent = activeBill.title;
  subtitleEl.textContent = `Total ticket: ${formatCents(
    totals.billGrandTotalCents,
    currency,
  )} · ${activeBill.items.length} artículos`;

  // Top banners (reconciliation, lock, profile recovery, silent fallback hint)
  const banners = [];
  if (live) {
    banners.push(`
      <div class="banner-bar ${totals.isFullyAssigned ? 'is-balanced' : 'is-pending'} tabular">
        <span>${
          totals.isFullyAssigned
            ? '✓ Cuenta cuadrada · 0,00 € por asignar'
            : `Faltan ${formatCents(totals.unassignedTotalCents, currency)} por asignar (${totals.unassignedItemsCount} art.)`
        }</span>
      </div>
    `);
  }

  if (state.isLocked) {
    banners.push(`
      <div class="banner-bar is-locked">
        <span>🔒 Cuenta bloqueada por el anfitrión · Importes finales congelados</span>
      </div>
    `);
  }

  // WhatsApp in-app browser -> Safari/Chrome disconnected profile recovery
  if (live && state.isFreshBrowserSession && !state.isLocked) {
    const disconnectedPeers = (state.liveSyncBill.participants || []).filter(
      (p) => !p.connected && !p.isHost && p.publicId !== state.yourPublicId,
    );
    if (disconnectedPeers.length > 0) {
      const recoveryChips = disconnectedPeers
        .map(
          (p) => `
            <button
              type="button"
              class="chip-btn"
              data-action="claim-profile"
              data-public-id="${escapeHtml(p.publicId)}"
            >Recuperar "${escapeHtml(p.name)}"</button>
          `,
        )
        .join('');
      banners.push(`
        <section class="recovery-card">
          <p class="recovery-title">¿Ya estabas en la mesa? Recupera tu nombre</p>
          <div class="fraction-chips">${recoveryChips}</div>
        </section>
      `);
    }
  }

  if (state.p2pStatus === 'reconnecting') {
    banners.push(`
      <div class="banner-bar is-pending">
        <span>Esperando al anfitrión… Tus toques se guardan en cola.</span>
        <div style="display:flex;gap:6px;flex-shrink:0;">
          <button type="button" class="chip-btn active" data-action="retry-p2p">Reconectar</button>
          <button type="button" class="chip-btn" data-action="enter-local">Modo local</button>
        </div>
      </div>
    `);
  }

  if (state.p2pStatus === 'local_fallback' && state.secretKey) {
    banners.push(`
      <div class="banner-bar is-pending">
        <span>Modo local · Puedes reconectar cuando el anfitrión vuelva a la app</span>
        <button type="button" class="chip-btn active" data-action="retry-p2p">Conectar</button>
      </div>
    `);
  }

  const colorDotsHtml = AVATAR_COLORS.map(
    (hex, index) => `
      <button
        type="button"
        class="color-dot ${index === session.colorIndex ? 'selected' : ''}"
        style="background: ${hex};"
        data-color-index="${index}"
        aria-label="Color ${index + 1}"
      ></button>
    `,
  ).join('');

  const participantsById = new Map(
    (state.liveSyncBill?.participants || []).map((p) => [p.publicId, p]),
  );

  const itemsHtml = activeBill.items
    .map((item) => {
      const isPerUnit = item.mode === 'perUnit' && item.qty > 1;
      const matchedLine = totals.selectedLines.find(
        (l) => l.itemId === item.id,
      );

      if (live) {
        const itemClaims = totals.itemClaimsMap.get(item.id) || [];
        const myClaim = itemClaims.find(
          (c) => c.publicId === state.yourPublicId,
        );
        const myShares = myClaim ? myClaim.shares : 0;
        const isSelected = myShares > 0;
        const totalClaimed = itemClaims.reduce((s, c) => s + c.shares, 0);
        const remainingUnits = isPerUnit
          ? Math.max(0, item.qty - totalClaimed)
          : 0;

        const presenceHtml =
          itemClaims.length > 0
            ? `<div class="presence-row">${itemClaims
                .map((c) => {
                  const p = participantsById.get(c.publicId);
                  if (!p) return '';
                  const color =
                    AVATAR_COLORS[Math.abs(p.colorIndex) % AVATAR_COLORS.length];
                  return `
                    <span class="presence-pill" style="background: ${color}20; color: ${color}; border: 1px solid ${color}55;">
                      <span class="presence-dot" style="background: ${color};">${escapeHtml(getInitials(p.name))}</span>
                      ${escapeHtml(p.name)}${c.shares > 1 ? ` ×${c.shares}` : ''}
                    </span>
                  `;
                })
                .join('')}</div>`
            : `<div class="item-meta">Sin asignar todavía</div>`;

        const liveControlsHtml =
          !state.isLocked && isPerUnit && (isSelected || remainingUnits > 0)
            ? `
              <div class="item-controls">
                <span class="item-meta">${
                  remainingUnits > 0
                    ? `Quedan ${remainingUnits} de ${item.qty} uds.`
                    : 'Todas las unidades asignadas'
                }</span>
                <div class="stepper">
                  <button class="stepper-btn" type="button" data-action="live-dec" data-item="${item.id}" ${myShares <= 0 ? 'disabled' : ''}>−</button>
                  <span class="stepper-value tabular">${myShares} ud.</span>
                  <button class="stepper-btn" type="button" data-action="live-inc" data-item="${item.id}" ${remainingUnits <= 0 ? 'disabled' : ''}>+</button>
                </div>
              </div>
            `
            : '';

        return `
          <article class="item-card ${isSelected ? 'selected' : ''} ${state.isLocked ? 'is-locked' : ''}">
            <div class="item-main" data-action="live-toggle" data-item="${item.id}">
              <div class="item-check">${isSelected ? '✓' : ''}</div>
              <div class="item-info">
                <div class="item-name">
                  ${item.qty > 1 ? `<span class="tabular">${item.qty}x</span> ` : ''}${escapeHtml(item.name)}
                </div>
                ${presenceHtml}
              </div>
              <div class="item-prices tabular">
                <div class="item-total">${formatCents(item.cents, currency)}</div>
                ${
                  matchedLine
                    ? `<div class="item-my-share">Tú: ${formatCents(matchedLine.amountCents, currency)}</div>`
                    : ''
                }
              </div>
            </div>
            ${liveControlsHtml}
          </article>
        `;
      }

      // Stateless / 4-second silent local fallback view
      const sel = session.selections[item.id] || null;
      const isSelected = Boolean(sel);
      let controlsHtml = '';
      if (isSelected) {
        if (sel.mode === 'units') {
          controlsHtml = `
            <div class="item-controls">
              <div class="stepper">
                <button class="stepper-btn" type="button" data-action="unit-dec" data-item="${item.id}" ${sel.units <= 0 ? 'disabled' : ''}>−</button>
                <span class="stepper-value tabular">${sel.units} / ${item.qty}</span>
                <button class="stepper-btn" type="button" data-action="unit-inc" data-item="${item.id}" ${sel.units >= item.qty ? 'disabled' : ''}>+</button>
              </div>
              <button class="chip-btn" type="button" data-action="switch-fraction" data-item="${item.id}">
                Compartir 1/N
              </button>
            </div>
          `;
        } else {
          const den = sel.denominator || 1;
          const presets = [1, 2, 3, 4, 5]
            .map(
              (n) => `
                <button
                  type="button"
                  class="chip-btn ${den === n ? 'active' : ''}"
                  data-action="set-den"
                  data-item="${item.id}"
                  data-den="${n}"
                >${n === 1 ? 'Solo yo' : `1/${n}`}</button>
              `,
            )
            .join('');
          controlsHtml = `
            <div class="item-controls">
              <div class="fraction-chips">${presets}</div>
              <div class="stepper">
                <button class="stepper-btn" type="button" data-action="den-dec" data-item="${item.id}" ${den <= 1 ? 'disabled' : ''}>−</button>
                <span class="stepper-value tabular">1/${den}</span>
                <button class="stepper-btn" type="button" data-action="den-inc" data-item="${item.id}" ${den >= 20 ? 'disabled' : ''}>+</button>
              </div>
              ${
                isPerUnit
                  ? `<button class="chip-btn" type="button" data-action="switch-units" data-item="${item.id}">Por uds.</button>`
                  : ''
              }
            </div>
          `;
        }
      }

      return `
        <article class="item-card ${isSelected ? 'selected' : ''}">
          <div class="item-main" data-action="toggle-item" data-item="${item.id}">
            <div class="item-check">${isSelected ? '✓' : ''}</div>
            <div class="item-info">
              <div class="item-name">
                ${item.qty > 1 ? `<span class="tabular">${item.qty}x</span> ` : ''}${escapeHtml(item.name)}
              </div>
              <div class="item-meta">
                ${isPerUnit ? 'Por unidades o compartido (1/N)' : 'Toca para marcar tu parte (1/N)'}
              </div>
            </div>
            <div class="item-prices tabular">
              <div class="item-total">${formatCents(item.cents, currency)}</div>
              ${
                matchedLine
                  ? `<div class="item-my-share">Tú: ${formatCents(matchedLine.amountCents, currency)}</div>`
                  : ''
              }
            </div>
          </div>
          ${controlsHtml}
        </article>
      `;
    })
    .join('');

  rootEl.innerHTML = `
    ${banners.join('')}
    <section class="card">
      <div class="identity-row">
        <div id="guest-avatar" class="avatar-circle" style="background: ${avatarColor};">
          ${escapeHtml(getInitials(session.name))}
        </div>
        <input
          id="guest-name-input"
          class="name-input"
          type="text"
          maxlength="32"
          placeholder="Tu nombre (ej. Ana)"
          value="${escapeHtml(session.name)}"
          ${state.isLocked ? 'disabled' : ''}
        />
      </div>
      <div class="color-dots">${colorDotsHtml}</div>
    </section>

    <div class="section-label">${live ? 'Mesa en directo · Toca tus platos' : 'Marca tus platos'}</div>
    ${itemsHtml}
  `;

  bindDynamicHandlers();

  bottomBarEl.classList.remove('hidden');
  summaryTotalEl.textContent = formatCents(totals.guestTotalCents, currency);

  const pendingCount = (session.pendingActions || []).length;
  const parts = [`${totals.selectedLines.length} art.`];
  if (totals.guestDiscountCents !== 0) {
    parts.push(`Dto ${formatCents(totals.guestDiscountCents, currency)}`);
  }
  if (totals.guestTipCents !== 0) {
    parts.push(`Propina +${formatCents(totals.guestTipCents, currency)}`);
  }
  if (pendingCount > 0 && state.p2pStatus === 'reconnecting') {
    parts.push(`${pendingCount} en cola`);
  }
  summaryBreakdownEl.textContent = parts.join(' · ');

  const hasSelection = totals.selectedLines.length > 0;
  whatsappBtn.disabled = !hasSelection;
  copyBtn.disabled = !hasSelection;
}

function bindDynamicHandlers() {
  const nameInput = document.getElementById('guest-name-input');
  const avatarEl = document.getElementById('guest-avatar');
  let profileTimer = null;

  nameInput?.addEventListener('input', (event) => {
    state.session.name = event.target.value;
    state.isFreshBrowserSession = false;
    if (avatarEl) avatarEl.textContent = getInitials(state.session.name);
    persistSession();

    clearTimeout(profileTimer);
    profileTimer = setTimeout(() => {
      state.p2pClient?.sendProfileUpdate({
        name: state.session.name,
        colorIndex: state.session.colorIndex,
      });
    }, 350);
  });

  rootEl.querySelectorAll('[data-color-index]').forEach((btn) => {
    btn.addEventListener('click', () => {
      if (state.isLocked) return;
      state.session.colorIndex = Number(btn.dataset.colorIndex);
      persistSession();
      state.p2pClient?.sendProfileUpdate({
        name: state.session.name,
        colorIndex: state.session.colorIndex,
      });
      renderView();
    });
  });

  rootEl.querySelectorAll('[data-action]').forEach((el) => {
    el.addEventListener('click', (event) => {
      event.stopPropagation();
      const action = el.dataset.action;

      if (action === 'retry-p2p') {
        state.p2pClient?.retryConnection({
          localSelections: isCollaborativeMode() ? null : state.session.selections,
          billItems: state.bill?.items || [],
        });
        return;
      }

      if (action === 'enter-local') {
        state.liveSyncBill = null;
        state.optimisticOverrides = {};
        state.p2pClient?.enterLocalMode();
        renderView();
        return;
      }

      if (action === 'claim-profile') {
        const targetId = el.dataset.publicId;
        state.isFreshBrowserSession = false;
        state.p2pClient?.sendClaimProfile(targetId);
        return;
      }

      const itemId = el.dataset.item;
      const activeBill = state.liveSyncBill || state.bill;
      const item = activeBill.items.find((i) => i.id === itemId);
      if (!item) return;

      // Collaborative P2P declarative actions (never send toggle!)
      if (isCollaborativeMode()) {
        if (state.isLocked) {
          showToast('La cuenta está bloqueada por el anfitrión.');
          return;
        }
        const claims = getEffectiveLiveClaims().filter(
          (c) => c.itemId === itemId,
        );
        const myClaim = claims.find((c) => c.publicId === state.yourPublicId);
        const myShares = myClaim ? myClaim.shares : 0;
        const totalClaimed = claims.reduce((s, c) => s + c.shares, 0);
        const isPerUnit = item.mode === 'perUnit' && item.qty > 1;
        const remaining = isPerUnit ? Math.max(0, item.qty - totalClaimed) : 0;

        let desiredSelected = false;
        let desiredShares = 0;

        if (action === 'live-toggle') {
          if (isPerUnit) {
            if (remaining > 0) {
              desiredSelected = true;
              desiredShares = myShares + 1;
            } else if (myShares > 0) {
              desiredSelected = false;
              desiredShares = 0;
            } else {
              showToast('Todas las unidades están asignadas.');
              return;
            }
          } else {
            desiredSelected = myShares === 0;
            desiredShares = desiredSelected ? 1 : 0;
          }
        } else if (action === 'live-inc') {
          if (remaining <= 0) return;
          desiredSelected = true;
          desiredShares = myShares + 1;
        } else if (action === 'live-dec') {
          desiredShares = Math.max(0, myShares - 1);
          desiredSelected = desiredShares > 0;
        } else {
          return;
        }

        // Optimistic UI update + idempotent declarative SET_CLAIM dispatch.
        state.optimisticOverrides[itemId] = {
          selected: desiredSelected,
          shares: desiredShares,
        };
        state.isFreshBrowserSession = false;
        state.p2pClient?.sendDeclarativeClaim({
          itemId,
          selected: desiredSelected,
          shares: desiredShares,
        });
        renderView();
        return;
      }

      // Stateless / 4-second silent local fallback interactions
      const current = state.session.selections[itemId];
      if (action === 'toggle-item') {
        if (current) {
          delete state.session.selections[itemId];
        } else if (item.mode === 'perUnit' && item.qty > 1) {
          state.session.selections[itemId] = { mode: 'units', units: 1 };
        } else {
          state.session.selections[itemId] = {
            mode: 'fraction',
            numerator: 1,
            denominator: 1,
          };
        }
      } else if (action === 'unit-inc' && current) {
        current.units = Math.min(item.qty, (current.units || 1) + 1);
      } else if (action === 'unit-dec' && current) {
        const next = (current.units || 1) - 1;
        if (next <= 0) delete state.session.selections[itemId];
        else current.units = next;
      } else if (action === 'switch-fraction') {
        state.session.selections[itemId] = {
          mode: 'fraction',
          numerator: 1,
          denominator: 2,
        };
      } else if (action === 'switch-units') {
        state.session.selections[itemId] = { mode: 'units', units: 1 };
      } else if (action === 'set-den') {
        state.session.selections[itemId] = {
          mode: 'fraction',
          numerator: 1,
          denominator: Number(el.dataset.den),
        };
      } else if (action === 'den-inc' && current) {
        current.denominator = Math.min(20, (current.denominator || 1) + 1);
      } else if (action === 'den-dec' && current) {
        current.denominator = Math.max(1, (current.denominator || 1) - 1);
      }

      persistSession();
      renderView();
    });
  });
}

function getCurrentWhatsAppMessage() {
  const activeBill = state.liveSyncBill || state.bill;
  const totals = isCollaborativeMode()
    ? computeLiveSummary()
    : calculateGuestTotals(state.bill, state.session.selections);
  if (totals.selectedLines.length === 0) return null;
  return buildGuestWhatsAppMessage({
    bill: activeBill,
    guestName: state.session.name,
    totals,
  });
}

function bindFooterActions() {
  statusPillEl.addEventListener('click', () => {
    if (!state.secretKey || !state.p2pClient) return;
    if (
      state.p2pStatus === 'local_fallback' ||
      state.p2pStatus === 'reconnecting'
    ) {
      state.p2pClient.retryConnection({
        localSelections: isCollaborativeMode() ? null : state.session.selections,
        billItems: state.bill?.items || [],
      });
    }
  });

  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') {
      state.p2pClient?.onEnvironmentWake();
    }
  });

  window.addEventListener('online', () => {
    state.p2pClient?.onEnvironmentWake();
  });

  whatsappBtn.addEventListener('click', () => {
    const text = getCurrentWhatsAppMessage();
    if (!text) return;
    window.open(
      `https://wa.me/?text=${encodeURIComponent(text)}`,
      '_blank',
      'noopener,noreferrer',
    );
  });

  copyBtn.addEventListener('click', async () => {
    const text = getCurrentWhatsAppMessage();
    if (!text) return;
    try {
      await navigator.clipboard.writeText(text);
      showToast('Resumen copiado al portapapeles');
    } catch {
      showToast('No se pudo copiar automáticamente');
    }
  });
}

async function bootFromHash() {
  state.p2pClient?.dispose();
  state.p2pClient = null;
  state.liveSyncBill = null;
  state.optimisticOverrides = {};
  state.yourPublicId = null;
  state.isLocked = false;

  purgeExpiredRooms();
  try {
    const parsed = await parseInviteHash(window.location.hash);
    if (!parsed) {
      renderEmptyState();
      return;
    }

    state.roomId = parsed.roomId;
    state.secretKey = parsed.secretKey;
    state.bill = parsed.bill;

    const existing = loadRoomSession(parsed.roomId);
    state.isFreshBrowserSession = !existing;
    state.session = existing ?? {
      clientId: generateClientId(),
      name: '',
      colorIndex: Math.floor(Math.random() * AVATAR_COLORS.length),
      selections: {},
      pendingActions: [],
      createdAt: Date.now(),
    };
    persistSession();

    // Render dishes INSTANTLY from #data= before WebRTC negotiation begins!
    state.p2pStatus = state.secretKey ? 'connecting' : 'local_fallback';
    renderView();

    // Launch background WebRTC P2P negotiation with 4-second silent fallback.
    if (state.secretKey && typeof RTCPeerConnection !== 'undefined') {
      state.p2pClient = new GuestP2pClient({
        roomId: state.roomId,
        secretKey: state.secretKey,
        session: state.session,
        onStatusChange: (status) => {
          state.p2pStatus = status;
          renderView();
        },
        onStateSync: (msg) => {
          state.liveSyncBill = msg.bill;
          state.isLocked = Boolean(msg.bill?.isLocked);
          if (msg.yourPublicId) {
            state.yourPublicId = msg.yourPublicId;
            const me = (msg.bill?.participants || []).find(
              (p) => p.publicId === msg.yourPublicId,
            );
            if (me && me.name && !state.session.name) {
              state.session.name = me.name;
              state.session.colorIndex = me.colorIndex;
              persistSession();
            }
          }
          // Clear confirmed optimistic overrides once Host sync arrives.
          if ((state.session.pendingActions || []).length === 0) {
            state.optimisticOverrides = {};
          }
          renderView();
        },
        onLockChanged: (locked) => {
          state.isLocked = locked;
          showToast(
            locked
              ? 'El anfitrión ha bloqueado la cuenta.'
              : 'Cuenta desbloqueada.',
          );
          renderView();
        },
        onActionRejected: (msg) => {
          state.optimisticOverrides = {};
          showToast(msg.message || 'Acción rechazada por el anfitrión.');
          renderView();
        },
        onRetryFailed: () => {
          showToast(
            'El anfitrión aún no responde. Comprueba que tenga A Mitas abierta e inténtalo de nuevo.',
          );
        },
        onSessionMutated: () => persistSession(),
      });
      state.p2pClient.start();
    }
  } catch (error) {
    renderEmptyState(error instanceof Error ? error.message : String(error));
  }
}

bindFooterActions();
window.addEventListener('hashchange', bootFromHash);
bootFromHash();
