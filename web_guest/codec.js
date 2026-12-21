/**
 * Stateless URL fragment codec interoperable with Dart's
 * `GzipBase64UrlPayloadCompressor` & `StatelessBillPayload` (schema v1).
 *
 * URL structure (never transmitted to any server):
 *   https://<user>.github.io/<repo>/#room=<ROOM_ID>&key=<SECRET_KEY>&data=<DATA>
 */

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder('utf-8');

/**
 * Decodes an unpadded Base64URL string into a Uint8Array.
 * @param {string} encoded
 * @returns {Uint8Array}
 */
export function base64UrlToBytes(encoded) {
  const clean = encoded.trim().replace(/-/g, '+').replace(/_/g, '/');
  const padLen = (4 - (clean.length % 4)) % 4;
  const padded = clean + '='.repeat(padLen);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

/**
 * Encodes a Uint8Array into an unpadded Base64URL string.
 * @param {Uint8Array} bytes
 * @returns {string}
 */
export function bytesToBase64Url(bytes) {
  let binary = '';
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

/**
 * Auto-detects compression format from magic bytes (`gzip`, `deflate`, or
 * `deflate-raw`) and decompresses using the native Web Streams API.
 * @param {Uint8Array} bytes
 * @returns {Promise<string>}
 */
async function inflateBytes(bytes) {
  let format = 'deflate-raw';
  if (bytes.length >= 2 && bytes[0] === 0x1f && bytes[1] === 0x8b) {
    format = 'gzip';
  } else if (bytes.length >= 2 && bytes[0] === 0x78) {
    format = 'deflate';
  }

  if (typeof DecompressionStream === 'undefined') {
    throw new Error('Tu navegador no soporta DecompressionStream nativo.');
  }

  const stream = new Blob([bytes])
    .stream()
    .pipeThrough(new DecompressionStream(format));
  const buffer = await new Response(stream).arrayBuffer();
  return textDecoder.decode(buffer);
}

/**
 * Compresses a UTF-8 JSON string using native GZip + unpadded Base64URL.
 * @param {string} jsonText
 * @returns {Promise<string>}
 */
export async function compressPayload(jsonText) {
  const rawBytes = textEncoder.encode(jsonText);
  const stream = new Blob([rawBytes])
    .stream()
    .pipeThrough(new CompressionStream('gzip'));
  const buffer = await new Response(stream).arrayBuffer();
  return bytesToBase64Url(new Uint8Array(buffer));
}

/**
 * Decompresses an unpadded Base64URL payload into its UTF-8 JSON string.
 * @param {string} encoded
 * @returns {Promise<string>}
 */
export async function decompressPayload(encoded) {
  const bytes = base64UrlToBytes(encoded);
  return inflateBytes(bytes);
}

/**
 * Validates and normalizes schema v1 compact JSON emitted by Flutter.
 * @param {object} raw
 */
export function decodeCompactBill(raw) {
  if (!raw || typeof raw !== 'object') {
    throw new Error('El contenido del enlace no es válido.');
  }
  const version = raw.v ?? 1;
  if (version !== 1) {
    throw new Error(`Versión de ticket no soportada: ${version}`);
  }
  if (!Array.isArray(raw.i)) {
    throw new Error('El ticket no contiene una lista de artículos válida.');
  }

  const currencyCode = String(raw.c || 'EUR').toUpperCase();
  const items = raw.i.map((entry, idx) => {
    if (!Array.isArray(entry) || entry.length < 4) {
      throw new Error(`Línea de artículo inválida en posición ${idx}.`);
    }
    const [id, name, cents, qty, modeCode = 0] = entry;
    return {
      id: String(id),
      name: String(name),
      cents: Math.trunc(Number(cents)),
      qty: Math.max(1, Math.trunc(Number(qty))),
      mode: modeCode === 1 ? 'perUnit' : 'shared',
    };
  });

  return {
    version,
    title: String(raw.t || 'Cuenta').trim() || 'Cuenta',
    currencyCode,
    items,
    discount: Array.isArray(raw.d) && raw.d.length === 2 ? raw.d : null,
    tip: Array.isArray(raw.p) && raw.p.length === 2 ? raw.p : null,
    tipAfterDiscount: raw.ta !== 0,
  };
}

/**
 * Parses a URL hash (`#room=...&key=...&data=...`) and returns the decoded
 * room credentials + bill. Returns `null` if the hash has no `#data=` param.
 * @param {string} hashString
 */
export async function parseInviteHash(hashString) {
  const clean = (hashString || '').replace(/^#/, '').trim();
  if (!clean) return null;

  const params = new URLSearchParams(clean);
  const data = params.get('data');
  if (!data) return null;

  const roomId = (params.get('room') || 'local').trim();
  const secretKey = (params.get('key') || '').trim();
  const jsonText = await decompressPayload(data);
  const compact = JSON.parse(jsonText);
  const bill = decodeCompactBill(compact);

  return { roomId, secretKey, bill };
}
