/**
 * Ephemeral multi-relay WebSocket signaling client over free public Nostr
 * relays (NIP-01 kind 24071) with AES-256-GCM payload encryption.
 *
 * Guests disconnect from relays the instant the WebRTC RTCDataChannel opens.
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
  'wss://relay.damus.io',
  'wss://nos.lol',
  'wss://relay.primal.net',
];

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
    this.pendingOutbox = [];
  }

  async connect({ roomId, secretKey }) {
    this.disconnect();
    this.roomId = roomId;
    this.secretKey = secretKey;
    this.topicHash = await deriveRoomTopicHash(roomId, secretKey);
    this.subId = `amitas_${this.topicHash.slice(0, 8)}`;

    const since = Math.floor(Date.now() / 1000) - 30;
    const reqFrame = JSON.stringify([
      'REQ',
      this.subId,
      {
        kinds: [NOSTR_EPHEMERAL_KIND],
        '#t': [this.topicHash],
        since,
      },
    ]);

    for (const url of this.relays) {
      try {
        const ws = this.webSocketFactory(url);
        this.sockets.set(url, ws);

        ws.onopen = () => {
          try {
            ws.send(reqFrame);
            for (const queuedFrame of this.pendingOutbox) {
              ws.send(queuedFrame);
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

    let sentAtLeastOnce = false;
    for (const ws of this.sockets.values()) {
      if (ws.readyState === 1) {
        try {
          ws.send(frame);
          sentAtLeastOnce = true;
        } catch {
          // Ignore single relay failure.
        }
      }
    }
    if (!sentAtLeastOnce) {
      this.pendingOutbox.push(frame);
      if (this.pendingOutbox.length > 20) this.pendingOutbox.shift();
    }
  }

  disconnect() {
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
    this.pendingOutbox = [];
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
