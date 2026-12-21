/**
 * Native WebRTC RTCDataChannel guest client for A Mitas Mode 2 P2P tables.
 *
 * Implements all critical resilience requirements:
 * 1. 4-second silent fallback on strict 4G/CGNAT -> switches cleanly to local
 *    mode with zero blocking errors.
 * 2. Disconnects from Nostr relays the instant RTCDataChannel opens.
 * 3. Optimistic UI + durable `pendingActions` queue (idempotent SET_CLAIM only).
 * 4. Automatic ICE restart when Host broadcasts `HOST_RESUMED` after returning
 *    from WhatsApp (`AppLifecycleState.resumed`).
 * 5. Profile recovery (`CLAIM_PROFILE`) when opening in Safari/Chrome without
 *    localStorage while disconnected profiles exist on the Host.
 */

import { NostrSignalingClient } from './nostr.js';
import { generateClientId } from './storage.js';

export const FALLBACK_TIMEOUT_MS = 4000;

export const RTC_CONFIG = {
  iceServers: [
    { urls: 'stun:stun.l.google.com:19302' },
    { urls: 'stun:stun1.l.google.com:19302' },
  ],
};

export class GuestP2pClient {
  constructor({
    roomId,
    secretKey,
    session,
    onStateSync = () => {},
    onLockChanged = () => {},
    onActionRejected = () => {},
    onStatusChange = () => {},
    onSessionMutated = () => {},
    fallbackTimeoutMs = FALLBACK_TIMEOUT_MS,
    signalingFactory = (opts) => new NostrSignalingClient(opts),
    peerConnectionFactory = (config) => new RTCPeerConnection(config),
    setTimeoutFn = (fn, ms) => setTimeout(fn, ms),
    clearTimeoutFn = (id) => clearTimeout(id),
  }) {
    this.roomId = roomId;
    this.secretKey = secretKey;
    this.session = session;
    this.onStateSync = onStateSync;
    this.onLockChanged = onLockChanged;
    this.onActionRejected = onActionRejected;
    this.onStatusChange = onStatusChange;
    this.onSessionMutated = onSessionMutated;
    this.fallbackTimeoutMs = fallbackTimeoutMs;
    this.signalingFactory = signalingFactory;
    this.peerConnectionFactory = peerConnectionFactory;
    this.setTimeoutFn = setTimeoutFn;
    this.clearTimeoutFn = clearTimeoutFn;

    this.status = 'idle'; // 'connecting' | 'live' | 'reconnecting' | 'local_fallback'
    this.hasConnectedOnce = false;
    this.peerId = null;
    this.pc = null;
    this.dc = null;
    this.signaling = null;
    this.fallbackTimer = null;
    this.lastResumeEpoch = 0;
    this.disposed = false;
  }

  /**
   * Starts ephemeral Nostr signaling + WebRTC handshake with a 4-second silent
   * fallback timer if strict CGNAT blocks direct P2P tunneling.
   */
  async start() {
    if (this.disposed) return;
    if (!this.secretKey) {
      this._setStatus('local_fallback');
      return;
    }

    this._setStatus(this.hasConnectedOnce ? 'reconnecting' : 'connecting');

    this._clearFallbackTimer();
    if (!this.hasConnectedOnce) {
      this.fallbackTimer = this.setTimeoutFn(() => {
        if (this.status === 'connecting') {
          // Silent 4-second fallback: disconnect relays & stay 100 % interactive
          // in local stateless mode with WhatsApp export.
          this._cleanupTransport();
          this.signaling?.disconnect();
          this._setStatus('local_fallback');
        }
      }, this.fallbackTimeoutMs);
    }

    try {
      this.signaling = this.signalingFactory({
        onSignal: (signal) => this._handleSignal(signal),
      });
      await this.signaling.connect({
        roomId: this.roomId,
        secretKey: this.secretKey,
      });
      await this._initiateOffer();
    } catch {
      if (!this.hasConnectedOnce) {
        this._clearFallbackTimer();
        this._setStatus('local_fallback');
      }
    }
  }

  /**
   * Sends a strictly declarative, idempotent `SET_CLAIM` action.
   * If the channel is temporarily closed, queues the action in `pendingActions`
   * (persisted in localStorage) without blocking the UI.
   */
  sendDeclarativeClaim({ itemId, selected, shares = 1 }) {
    const action = {
      type: 'SET_CLAIM',
      actionId: generateClientId(),
      itemId,
      selected: Boolean(selected),
      shares: Math.max(0, Math.trunc(shares)),
    };

    // Keep latest desired action in pendingActions until Host ACKs it.
    this.session.pendingActions = [
      ...(this.session.pendingActions || []),
      action,
    ];
    this.onSessionMutated(this.session);

    if (this.isChannelOpen()) {
      this._sendRaw(action);
    }
    return action;
  }

  /**
   * Sends a profile name/color update over the live channel.
   */
  sendProfileUpdate({ name, colorIndex }) {
    if (!this.isChannelOpen()) return;
    this._sendRaw({
      type: 'UPDATE_PROFILE',
      name,
      colorIndex,
    });
  }

  /**
   * Requests recovering a disconnected participant's public profile when
   * switching from WhatsApp's in-app browser to Safari/Chrome.
   */
  sendClaimProfile(targetPublicId) {
    if (!this.isChannelOpen() || !targetPublicId) return;
    this._sendRaw({
      type: 'CLAIM_PROFILE',
      clientId: this.session.clientId,
      targetPublicId,
    });
  }

  /**
   * Manually retries WebRTC connection from silent local fallback mode.
   */
  async retryConnection() {
    this.hasConnectedOnce = false;
    await this.start();
  }

  isChannelOpen() {
    return Boolean(this.dc && this.dc.readyState === 'open');
  }

  dispose() {
    this.disposed = true;
    this._clearFallbackTimer();
    this._cleanupTransport();
    this.signaling?.disconnect();
  }

  async _initiateOffer() {
    this._cleanupTransport();
    this.peerId = `g_${generateClientId().slice(0, 12)}`;

    const pc = this.peerConnectionFactory(RTC_CONFIG);
    this.pc = pc;

    const dc = pc.createDataChannel('amitas', { ordered: true });
    this.dc = dc;

    dc.onopen = () => {
      this._clearFallbackTimer();
      this.hasConnectedOnce = true;
      // Disconnect from Nostr relays once direct P2P DataChannel is open!
      this.signaling?.disconnect();
      this._setStatus('live');

      // Send JOIN with private clientId + any queued pendingActions.
      this._sendRaw({
        type: 'JOIN',
        clientId: this.session.clientId,
        name: this.session.name || '',
        colorIndex: this.session.colorIndex ?? 0,
        pendingActions: this.session.pendingActions || [],
      });
    };

    dc.onmessage = (event) => {
      this._handleDataChannelMessage(event.data);
    };

    dc.onclose = () => {
      if (this.disposed) return;
      if (this.hasConnectedOnce) {
        this._enterHostReconnectMode();
      }
    };

    pc.onicecandidate = (event) => {
      if (!event.candidate || !this.signaling) return;
      this.signaling.publish({
        s: 'ICE',
        from: this.peerId,
        to: 'host',
        candidate: {
          candidate: event.candidate.candidate,
          sdpMid: event.candidate.sdpMid,
          sdpMLineIndex: event.candidate.sdpMLineIndex,
        },
      });
    };

    pc.onconnectionstatechange = () => {
      const state = pc.connectionState;
      if (
        (state === 'disconnected' || state === 'failed' || state === 'closed') &&
        this.hasConnectedOnce &&
        !this.disposed
      ) {
        this._enterHostReconnectMode();
      }
    };

    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);

    await this.signaling.publish({
      s: 'OFFER',
      peerId: this.peerId,
      sdp: offer.sdp,
      sdpType: offer.type || 'offer',
    });
  }

  async _enterHostReconnectMode() {
    if (this.status === 'reconnecting') return;
    this._setStatus('reconnecting');
    this._cleanupTransport();

    // Quietly reconnect to Nostr relays to catch Host's `HOST_RESUMED` signal
    // when the Host returns from WhatsApp (`AppLifecycleState.resumed`).
    try {
      if (!this.signaling) {
        this.signaling = this.signalingFactory({
          onSignal: (signal) => this._handleSignal(signal),
        });
      }
      await this.signaling.connect({
        roomId: this.roomId,
        secretKey: this.secretKey,
      });
    } catch {
      // Remain in optimistic reconnecting mode cleanly.
    }
  }

  async _handleSignal(signal) {
    if (this.disposed) return;

    if (signal.s === 'ANSWER' && signal.to === this.peerId && this.pc) {
      try {
        await this.pc.setRemoteDescription({
          type: signal.sdpType || 'answer',
          sdp: signal.sdp,
        });
      } catch {
        // Ignore stale answer.
      }
      return;
    }

    if (signal.s === 'ICE' && signal.to === this.peerId && this.pc) {
      try {
        if (signal.candidate) {
          await this.pc.addIceCandidate(signal.candidate);
        }
      } catch {
        // Ignore stale ICE candidates.
      }
      return;
    }

    if (signal.s === 'HOST_RESUMED') {
      const epoch = Number(signal.epoch || 0);
      if (epoch > this.lastResumeEpoch) {
        this.lastResumeEpoch = epoch;
        if (!this.isChannelOpen()) {
          await this._initiateOffer();
        }
      }
    }
  }

  _handleDataChannelMessage(rawData) {
    if (typeof rawData !== 'string') return;
    try {
      const msg = JSON.parse(rawData);
      if (!msg || typeof msg !== 'object') return;

      if (msg.type === 'STATE_SYNC') {
        // Drop acknowledged actionIds from local pendingActions queue.
        if (Array.isArray(msg.ackedActionIds) && msg.ackedActionIds.length > 0) {
          const ackSet = new Set(msg.ackedActionIds);
          this.session.pendingActions = (this.session.pendingActions || []).filter(
            (a) => !ackSet.has(a.actionId),
          );
          this.onSessionMutated(this.session);
        }
        this.onStateSync(msg);
      } else if (msg.type === 'LOCK_BILL') {
        this.onLockChanged(Boolean(msg.locked));
      } else if (msg.type === 'ACTION_REJECTED') {
        if (msg.actionId) {
          this.session.pendingActions = (this.session.pendingActions || []).filter(
            (a) => a.actionId !== msg.actionId,
          );
          this.onSessionMutated(this.session);
        }
        this.onActionRejected(msg);
      }
    } catch {
      // Ignore malformed messages safely.
    }
  }

  _sendRaw(payload) {
    if (!this.isChannelOpen()) return;
    try {
      this.dc.send(JSON.stringify(payload));
    } catch {
      // Handled on channel close.
    }
  }

  _cleanupTransport() {
    if (this.dc) {
      try {
        this.dc.onopen = null;
        this.dc.onclose = null;
        this.dc.onmessage = null;
        this.dc.close();
      } catch {
        // Ignore close errors.
      }
      this.dc = null;
    }
    if (this.pc) {
      try {
        this.pc.onicecandidate = null;
        this.pc.onconnectionstatechange = null;
        this.pc.close();
      } catch {
        // Ignore close errors.
      }
      this.pc = null;
    }
  }

  _clearFallbackTimer() {
    if (this.fallbackTimer !== null) {
      this.clearTimeoutFn(this.fallbackTimer);
      this.fallbackTimer = null;
    }
  }

  _setStatus(nextStatus) {
    if (this.status === nextStatus) return;
    this.status = nextStatus;
    this.onStatusChange(nextStatus);
  }
}
