/**
 * Per-room resilient localStorage state for `/web_guest`.
 *
 * Key format: `mesa_<ROOM_ID>`
 * Stores: `{ clientId, name, colorIndex, selections, pendingActions, createdAt }`
 * Automatically purges stale rooms older than 24 hours on startup.
 */

const ROOM_PREFIX = 'mesa_';
const TTL_MS = 24 * 60 * 60 * 1000;

/**
 * Generates a RFC 4122 UUID v4 using Web Crypto when available.
 * @returns {string}
 */
export function generateClientId() {
  if (globalThis.crypto && typeof globalThis.crypto.randomUUID === 'function') {
    return globalThis.crypto.randomUUID();
  }
  const bytes = new Uint8Array(16);
  if (globalThis.crypto && typeof globalThis.crypto.getRandomValues === 'function') {
    globalThis.crypto.getRandomValues(bytes);
  } else {
    for (let i = 0; i < 16; i += 1) {
      bytes[i] = Math.floor(Math.random() * 256);
    }
  }
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

/**
 * Removes all `mesa_*` entries older than 24 hours.
 * @param {Storage} [storage]
 * @param {number} [nowMs]
 */
export function purgeExpiredRooms(
  storage = globalThis.localStorage,
  nowMs = Date.now(),
) {
  if (!storage) return 0;
  const keysToRemove = [];
  for (let i = 0; i < storage.length; i += 1) {
    const key = storage.key(i);
    if (!key || !key.startsWith(ROOM_PREFIX)) continue;
    try {
      const raw = storage.getItem(key);
      if (!raw) continue;
      const parsed = JSON.parse(raw);
      const createdAt = Number(parsed.createdAt || 0);
      if (!createdAt || nowMs - createdAt > TTL_MS) {
        keysToRemove.push(key);
      }
    } catch {
      keysToRemove.push(key);
    }
  }
  for (const key of keysToRemove) {
    storage.removeItem(key);
  }
  return keysToRemove.length;
}

/**
 * Loads an existing room session or returns `null` if none exists.
 * @param {string} roomId
 * @param {Storage} [storage]
 */
export function loadRoomSession(roomId, storage = globalThis.localStorage) {
  if (!storage || !roomId) return null;
  try {
    const raw = storage.getItem(`${ROOM_PREFIX}${roomId}`);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || !parsed.clientId) return null;
    return {
      clientId: String(parsed.clientId),
      name: String(parsed.name || ''),
      colorIndex: Number.isInteger(parsed.colorIndex) ? parsed.colorIndex : 0,
      selections:
        parsed.selections && typeof parsed.selections === 'object'
          ? parsed.selections
          : {},
      pendingActions: Array.isArray(parsed.pendingActions)
        ? parsed.pendingActions
        : [],
      createdAt: Number(parsed.createdAt || Date.now()),
    };
  } catch {
    return null;
  }
}

/**
 * Persists the room session under `mesa_<ROOM_ID>`.
 * @param {string} roomId
 * @param {object} session
 * @param {Storage} [storage]
 */
export function saveRoomSession(
  roomId,
  session,
  storage = globalThis.localStorage,
) {
  if (!storage || !roomId) return;
  try {
    storage.setItem(`${ROOM_PREFIX}${roomId}`, JSON.stringify(session));
  } catch {
    // Ignore private-browsing quota errors gracefully.
  }
}
