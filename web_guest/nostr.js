/**
 * Ephemeral multi-relay WebSocket signaling client over free public Nostr
 * relays (NIP-01 kind 24071) with AES-256-GCM payload encryption.
 *
 * Waits briefly for at least one relay handshake before returning from
 * `connect()` and replays recent outbound frames (8 s TTL) to slower-opening
 * relays so OFFER/ICE/HOST_RESUMED packets are never lost in transit.
 */

import {
  buildSignedNostrEvent,
  decryptSignal,
  derivePublicKeyHex,
  deriveRoomTopicHash,
  encryptSignal,
  generatePrivateKeyHex,
  NOSTR_EPHEMERAL_KIND,
} from './crypto.js';

export const DEFAULT_NOSTR_RELAYS = [
  'wss://nostr.mom',
  'wss://nos.lol',
  'wss://relay.primal.net',
  'wss://relay.snort.social',
];

const OUTBOX_TTL_MS = 8000;

export class NostrSignalingClient {
  constructor({
    relays = DEFAULT_NOSTR_RELAYS,
    webSocketFactory = (url) => new WebSocket(url),
    onSignal = () => {},
  } = {}) {
    this.relays = relays;
    this.webSocketFactory = webSocketFactory;
    this.onSignal = onSignal;

    this.sockets = new Map();
    this.seenIds = new Set();
    this.roomId = null;
    this.secretKey = null;
    this.topicHash = null;
    this.subId = null;
    this.privateKeyHex = generatePrivateKeyHex();
    this.publicKeyHex = derivePublicKeyHex(this.privateKeyHex);
    this.recentOutbox = [];
    this.connectGen = 0;
  }

  async connect({ roomId, secretKey, readyTimeoutMs = 1500 }) {
    this.disconnect();
    this.connectGen += 1;
    const gen = this.connectGen;

    this.roomId = roomId;
    this.secretKey = secretKey;
    this.topicHash = await deriveRoomTopicHash(roomId, secretKey);
    this.subId = `amitas_${this.topicHash.slice(0, 8)}`;

    const since = Math.floor(Date.now() / 1000) - 45;
    const reqFrame = JSON.stringify([
      'REQ',
      this.subId,
      {
        kinds: [NOSTR_EPHEMERAL_KIND],
        '#t': [this.topicHash],
        since,
      },
    ]);

    let resolveAnyOpen;
    const anyOpenPromise = new Promise((resolve) => {
      resolveAnyOpen = resolve;
    });

    for (const url of this.relays) {
      try {
        const ws = this.webSocketFactory(url);
        this.sockets.set(url, ws);

        ws.onopen = () => {
          if (gen !== this.connectGen) {
            try {
              ws.close();
            } catch {
              // Ignore close error.
            }
            return;
          }
          resolveAnyOpen();
          try {
            ws.send(reqFrame);
            this._pruneOutbox();
            for (const entry of this.recentOutbox) {
              ws.send(entry.frame);
            }
          } catch {
            // Ignore transient open race errors.
          }
        };

        ws.onmessage = (event) => {
          this._handleFrame(event.data);
        };

        ws.onerror = () => {
          this.sockets.delete(url);
        };

        ws.onclose = () => {
          this.sockets.delete(url);
        };
      } catch {
        this.sockets.delete(url);
      }
    }

    await Promise.race([
      anyOpenPromise,
      new Promise((resolve) => setTimeout(resolve, readyTimeoutMs)),
    ]);
  }

  async publish(signalPayload) {
    if (!this.roomId || !this.secretKey || !this.topicHash) return;
    const encryptedContent = await encryptSignal(
      JSON.stringify(signalPayload),
      this.secretKey,
      this.roomId,
    );
    const event = await buildSignedNostrEvent({
      privateKeyHex: this.privateKeyHex,
      roomTopicHash: this.topicHash,
      encryptedContent,
    });
    this.seenIds.add(event.id);
    const frame = JSON.stringify(['EVENT', event]);

    this._pruneOutbox();
    this.recentOutbox.push({ frame, createdAt: Date.now() });
    if (this.recentOutbox.length > 25) {
      this.recentOutbox.shift();
    }

    for (const ws of this.sockets.values()) {
      if (ws.readyState === 1) {
        try {
          ws.send(frame);
        } catch {
          // Ignore single relay failure.
        }
      }
    }
  }

  disconnect() {
    this.connectGen += 1;
    for (const ws of this.sockets.values()) {
      try {
        if (ws.readyState === 1 && this.subId) {
          ws.send(JSON.stringify(['CLOSE', this.subId]));
        }
        ws.close();
      } catch {
        // Ignore already-closed sockets.
      }
    }
    this.sockets.clear();
    this.recentOutbox = [];
  }

  _pruneOutbox() {
    const cutoff = Date.now() - OUTBOX_TTL_MS;
    this.recentOutbox = this.recentOutbox.filter(
      (entry) => entry.createdAt >= cutoff,
    );
  }

  async _handleFrame(rawData) {
    if (typeof rawData !== 'string') return;
    try {
      const parsed = JSON.parse(rawData);
      if (!Array.isArray(parsed) || parsed[0] !== 'EVENT' || !parsed[2]) return;
      const ev = parsed[2];
      if (!ev.id || !ev.content) return;
      if (ev.pubkey === this.publicKeyHex) return;
      if (this.seenIds.has(ev.id)) return;
      this.seenIds.add(ev.id);

      const plaintext = await decryptSignal(
        ev.content,
        this.secretKey,
        this.roomId,
      );
      const signal = JSON.parse(plaintext);
      if (signal && typeof signal === 'object') {
        this.onSignal(signal);
      }
    } catch {
      // Ignore unauthenticated or unrelated frames silently.
    }
  }
}
