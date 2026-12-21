/**
 * Zero-dependency WebCrypto AES-256-GCM + pure BigInt secp256k1 BIP-340
 * Schnorr signer for NIP-01 Nostr ephemeral signaling events (kind 24071).
 *
 * Byte-for-byte interoperable with Dart's `AesGcmSignalingCrypto` and
 * `NostrBip340Signer`.
 */

import { base64UrlToBytes, bytesToBase64Url } from './codec.js';

export const NOSTR_EPHEMERAL_KIND = 24071;

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder('utf-8');

const P = 0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2fn;
const N = 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141n;
const GX = 0x79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798n;
const GY = 0x483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8n;
const P_PLUS_1_DIV_4 = (P + 1n) >> 2n;
const G = { x: GX, y: GY };

function getCrypto() {
  if (!globalThis.crypto || !globalThis.crypto.subtle) {
    throw new Error('WebCrypto no está disponible en este contexto.');
  }
  return globalThis.crypto;
}

async function sha256Bytes(data) {
  const digest = await getCrypto().subtle.digest('SHA-256', data);
  return new Uint8Array(digest);
}

function bytesToHex(bytes) {
  let out = '';
  for (let i = 0; i < bytes.length; i += 1) {
    out += bytes[i].toString(16).padStart(2, '0');
  }
  return out;
}

function hexToBytes(hex) {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i += 1) {
    out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function bytesToBigInt(bytes) {
  let value = 0n;
  for (let i = 0; i < bytes.length; i += 1) {
    value = (value << 8n) | BigInt(bytes[i]);
  }
  return value;
}

function bigIntTo32Bytes(value) {
  return hexToBytes(value.toString(16).padStart(64, '0'));
}

function mod(a, m) {
  const r = a % m;
  return r >= 0n ? r : r + m;
}

function modPow(base, exp, m) {
  let result = 1n;
  let b = mod(base, m);
  let e = exp;
  while (e > 0n) {
    if ((e & 1n) === 1n) result = mod(result * b, m);
    e >>= 1n;
    b = mod(b * b, m);
  }
  return result;
}

function modInverse(a, m) {
  return modPow(a, m - 2n, m);
}

function pointAdd(p1, p2) {
  if (!p1) return p2;
  if (!p2) return p1;
  if (p1.x === p2.x && p1.y !== p2.y) return null;

  let lam;
  if (p1.x === p2.x && p1.y === p2.y) {
    lam = mod(3n * p1.x * p1.x * modInverse(2n * p1.y, P), P);
  } else {
    lam = mod((p2.y - p1.y) * modInverse(p2.x - p1.x, P), P);
  }

  const x3 = mod(lam * lam - p1.x - p2.x, P);
  const y3 = mod(lam * (p1.x - x3) - p1.y, P);
  return { x: x3, y: y3 };
}

function scalarMult(k, point) {
  let result = null;
  let addend = point;
  let scalar = k;
  while (scalar > 0n) {
    if ((scalar & 1n) === 1n) result = pointAdd(result, addend);
    addend = pointAdd(addend, addend);
    scalar >>= 1n;
  }
  return result;
}

function liftX(x) {
  if (x < 0n || x >= P) return null;
  const c = mod(modPow(x, 3n, P) + 7n, P);
  const y = modPow(c, P_PLUS_1_DIV_4, P);
  if (mod(y * y, P) !== c) return null;
  return { x, y: (y & 1n) === 0n ? y : P - y };
}

async function taggedHash(tag, dataBytes) {
  const tagHash = await sha256Bytes(textEncoder.encode(tag));
  const combined = new Uint8Array(tagHash.length * 2 + dataBytes.length);
  combined.set(tagHash, 0);
  combined.set(tagHash, tagHash.length);
  combined.set(dataBytes, tagHash.length * 2);
  return sha256Bytes(combined);
}

async function resolveAesKey(secretKeyBase64Url) {
  let keyBytes = null;
  try {
    const decoded = base64UrlToBytes(secretKeyBase64Url);
    if (decoded.length === 32) keyBytes = decoded;
  } catch {
    // Fall through to SHA-256 derivation.
  }
  if (!keyBytes) {
    keyBytes = await sha256Bytes(textEncoder.encode(secretKeyBase64Url.trim()));
  }
  return getCrypto().subtle.importKey(
    'raw',
    keyBytes,
    { name: 'AES-GCM' },
    false,
    ['encrypt', 'decrypt'],
  );
}

/**
 * Derives an opaque 32-hex-char Nostr `#t` topic tag from roomId + secretKey.
 */
export async function deriveRoomTopicHash(roomId, secretKeyBase64Url) {
  const digest = await sha256Bytes(
    textEncoder.encode(`amitas:topic:${roomId}:${secretKeyBase64Url}`),
  );
  return bytesToHex(digest.subarray(0, 16));
}

/**
 * Encrypts a UTF-8 signaling payload using AES-256-GCM bound to `roomId` AAD.
 * Returns unpadded Base64URL of `iv(12B) || ciphertext || tag(16B)`.
 */
export async function encryptSignal(plaintext, secretKeyBase64Url, roomId) {
  const key = await resolveAesKey(secretKeyBase64Url);
  const iv = new Uint8Array(12);
  getCrypto().getRandomValues(iv);
  const aad = textEncoder.encode(`amitas:sig:${roomId}`);

  const encryptedBuffer = await getCrypto().subtle.encrypt(
    { name: 'AES-GCM', iv, additionalData: aad },
    key,
    textEncoder.encode(plaintext),
  );
  const encryptedBytes = new Uint8Array(encryptedBuffer);
  const combined = new Uint8Array(iv.length + encryptedBytes.length);
  combined.set(iv, 0);
  combined.set(encryptedBytes, iv.length);
  return bytesToBase64Url(combined);
}

/**
 * Authenticates and decrypts a Base64URL AES-256-GCM signaling ciphertext.
 */
export async function decryptSignal(
  ciphertextBase64Url,
  secretKeyBase64Url,
  roomId,
) {
  const combined = base64UrlToBytes(ciphertextBase64Url);
  if (combined.length < 28) {
    throw new Error('Ciphertext truncado.');
  }
  const iv = combined.subarray(0, 12);
  const cipherAndTag = combined.subarray(12);
  const key = await resolveAesKey(secretKeyBase64Url);
  const aad = textEncoder.encode(`amitas:sig:${roomId}`);

  const clearBuffer = await getCrypto().subtle.decrypt(
    { name: 'AES-GCM', iv, additionalData: aad },
    key,
    cipherAndTag,
  );
  return textDecoder.decode(clearBuffer);
}

/**
 * Generates an ephemeral secp256k1 32-byte private key (64 lowercase hex).
 */
export function generatePrivateKeyHex() {
  const bytes = new Uint8Array(32);
  for (;;) {
    getCrypto().getRandomValues(bytes);
    const d = bytesToBigInt(bytes);
    if (d > 0n && d < N) return bytesToHex(bytes);
  }
}

/**
 * Derives the 32-byte x-only public key (64 lowercase hex) from privateKeyHex.
 */
export function derivePublicKeyHex(privateKeyHex) {
  const d = BigInt(`0x${privateKeyHex}`);
  const point = scalarMult(d, G);
  return bytesToHex(bigIntTo32Bytes(point.x));
}

/**
 * Signs a 32-byte message with BIP-340 Schnorr.
 */
export async function signSchnorrHex(
  message32Bytes,
  privateKeyHex,
  auxRandBytes = null,
) {
  const dPrime = BigInt(`0x${privateKeyHex}`);
  const pPoint = scalarMult(dPrime, G);
  const d = (pPoint.y & 1n) === 0n ? dPrime : N - dPrime;
  const dBytes = bigIntTo32Bytes(d);
  const pxBytes = bigIntTo32Bytes(pPoint.x);

  const aux = auxRandBytes ?? new Uint8Array(32);
  if (!auxRandBytes) getCrypto().getRandomValues(aux);
  const auxHash = await taggedHash('BIP0340/aux', aux);
  const t = new Uint8Array(32);
  for (let i = 0; i < 32; i += 1) t[i] = dBytes[i] ^ auxHash[i];

  const nonceInput = new Uint8Array(96);
  nonceInput.set(t, 0);
  nonceInput.set(pxBytes, 32);
  nonceInput.set(message32Bytes, 64);
  const rand = await taggedHash('BIP0340/nonce', nonceInput);
  const kPrime = mod(bytesToBigInt(rand), N);
  if (kPrime === 0n) throw new Error('Derived zero Schnorr nonce.');

  const rPoint = scalarMult(kPrime, G);
  const k = (rPoint.y & 1n) === 0n ? kPrime : N - kPrime;
  const rxBytes = bigIntTo32Bytes(rPoint.x);

  const challengeInput = new Uint8Array(96);
  challengeInput.set(rxBytes, 0);
  challengeInput.set(pxBytes, 32);
  challengeInput.set(message32Bytes, 64);
  const eHash = await taggedHash('BIP0340/challenge', challengeInput);
  const e = mod(bytesToBigInt(eHash), N);
  const s = mod(k + e * d, N);

  const sig = new Uint8Array(64);
  sig.set(rxBytes, 0);
  sig.set(bigIntTo32Bytes(s), 32);
  return bytesToHex(sig);
}

/**
 * Verifies a 64-byte BIP-340 Schnorr signature against a 32-byte x-only pubkey.
 */
export async function verifySchnorrHex(
  message32Bytes,
  publicKeyHex,
  signatureHex,
) {
  try {
    if (publicKeyHex.length !== 64 || signatureHex.length !== 128) return false;
    const px = BigInt(`0x${publicKeyHex}`);
    const pPoint = liftX(px);
    if (!pPoint) return false;

    const sigBytes = hexToBytes(signatureHex);
    const r = bytesToBigInt(sigBytes.subarray(0, 32));
    const s = bytesToBigInt(sigBytes.subarray(32, 64));
    if (r >= P || s >= N) return false;

    const challengeInput = new Uint8Array(96);
    challengeInput.set(sigBytes.subarray(0, 32), 0);
    challengeInput.set(bigIntTo32Bytes(px), 32);
    challengeInput.set(message32Bytes, 64);
    const eHash = await taggedHash('BIP0340/challenge', challengeInput);
    const e = mod(bytesToBigInt(eHash), N);

    const sG = scalarMult(s, G);
    const negEP = scalarMult(mod(N - e, N), pPoint);
    const rPoint = pointAdd(sG, negEP);

    return Boolean(rPoint && (rPoint.y & 1n) === 0n && rPoint.x === r);
  } catch {
    return false;
  }
}

/**
 * Builds and signs a complete NIP-01 Nostr ephemeral event (kind 24071).
 */
export async function buildSignedNostrEvent({
  privateKeyHex,
  roomTopicHash,
  encryptedContent,
  kind = NOSTR_EPHEMERAL_KIND,
  createdAt = Math.floor(Date.now() / 1000),
}) {
  const pubkey = derivePublicKeyHex(privateKeyHex);
  const tags = [['t', roomTopicHash]];
  const serialized = JSON.stringify([
    0,
    pubkey,
    createdAt,
    kind,
    tags,
    encryptedContent,
  ]);
  const idBytes = await sha256Bytes(textEncoder.encode(serialized));
  const id = bytesToHex(idBytes);
  const sig = await signSchnorrHex(idBytes, privateKeyHex);

  return {
    id,
    pubkey,
    created_at: createdAt,
    kind,
    tags,
    content: encryptedContent,
    sig,
  };
}
