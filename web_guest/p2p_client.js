/**
 * Native WebRTC RTCDataChannel guest client for A Mitas Mode 2 P2P tables.
 *
 * Resilience features:
 * 1. 4-second silent fallback on initial CGNAT/offline open -> local mode.
 * 2. Reconnectable from `local_fallback` at any time (with automatic sync of
 *    dishes already marked in local mode via idempotent `SET_CLAIM` actions!).
 * 3. Application-level `PING`/`PONG` heartbeat (4 s interval, 10 s dead
 *    threshold) to detect Host backgrounding quickly instead of waiting on
 *    zombie SCTP timers.
 * 4. Active periodic ICE-restart `OFFER` retries while `reconnecting` (plus
 *    instant retry on `HOST_RESUMED`, tab focus, or network restore).
 * 5. Buffers early remote ICE candidates before `setRemoteDescription`.
 * 6. Disconnects from Nostr relays the instant `RTCDataChannel` opens.
 */

import { NostrSignalingClient } from './nostr.js';
import { generateClientId } from './storage.js';

export const FALLBACK_TIMEOUT_MS = 4000;
export const MANUAL_RETRY_TIMEOUT_MS = 8000;
export const HEARTBEAT_INTERVAL_MS = 4000;
export const HEARTBEAT_ZOMBIE_MS = 10000;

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
    onRetryFailed = () => {},
    fallbackTimeoutMs = FALLBACK_TIMEOUT_MS,
    manualRetryTimeoutMs = MANUAL_RETRY_TIMEOUT_MS,
    heartbeatIntervalMs = HEARTBEAT_INTERVAL_MS,
    heartbeatZombieMs = HEARTBEAT_ZOMBIE_MS,
    signalingFactory = (opts) => new NostrSignalingClient(opts),
    peerConnectionFactory = (config) => new RTCPeerConnection(config),
    setTimeoutFn = (fn, ms) => setTimeout(fn, ms),
    clearTimeoutFn = (id) => clearTimeout(id),
    setIntervalFn = (fn, ms) => setInterval(fn, ms),
    clearIntervalFn = (id) => clearInterval(id),
    nowFn = () => Date.now(),
  }) {
    this.roomId = roomId;
    this.secretKey = secretKey;
    this.session = session;
    this.onStateSync = onStateSync;
    this.onLockChanged = onLockChanged;
    this.onActionRejected = onActionRejected;
    this.onStatusChange = onStatusChange;
    this.onSessionMutated = onSessionMutated;
    this.onRetryFailed = onRetryFailed;
    this.fallbackTimeoutMs = fallbackTimeoutMs;
    this.manualRetryTimeoutMs = manualRetryTimeoutMs;
    this.heartbeatIntervalMs = heartbeatIntervalMs;
    this.heartbeatZombieMs = heartbeatZombieMs;
    this.signalingFactory = signalingFactory;
    this.peerConnectionFactory = peerConnectionFactory;
    this.setTimeoutFn = setTimeoutFn;
    this.clearTimeoutFn = clearTimeoutFn;
    this.setIntervalFn = setIntervalFn;
    this.clearIntervalFn = clearIntervalFn;
    this.nowFn = nowFn;

    this.status = 'idle'; // 'connecting' | 'live' | 'reconnecting' | 'local_fallback'
    this.hasConnectedOnce = false;
    this.peerId = null;
    this.pc = null;
    this.dc = null;
    this.signaling = null;
    this.fallbackTimer = null;
    this.reconnectRetryTimer = null;
    this.heartbeatTimer = null;
    this.reconnectAttempt = 0;
    this.lastActivityAt = 0;
    this.lastResumeEpoch = 0;
    this.remoteDescriptionSet = false;
    this.pendingIceCandidates = [];
    this.isManualRetry = false;
    this.disposed = false;
  }

  /**
   * Starts ephemeral Nostr signaling + WebRTC handshake with a silent fallback
   * timer if strict CGNAT blocks direct P2P tunneling.
   */
  async start({ timeoutMs = this.fallbackTimeoutMs, manual = false } = {}) {
    if (this.disposed) return;
    if (!this.secretKey) {
      this._setStatus('local_fallback');
      return;
    }

    this.isManualRetry = manual;
    this._clearReconnectTimer();
    this._stopHeartbeat();
    this._setStatus(this.hasConnectedOnce && !manual ? 'reconnecting' : 'connecting');

    this._clearFallbackTimer();
    if (!this.hasConnectedOnce || manual) {
      this.fallbackTimer = this.setTimeoutFn(() => {
        if (this.status === 'connecting') {
          this._cleanupTransport();
          this.signaling?.disconnect();
          this._setStatus('local_fallback');
          if (manual) {
            this.onRetryFailed();
          }
        }
      }, timeoutMs);
    }

    try {
      this.signaling?.disconnect();
      this.signaling = this.signalingFactory({
        onSignal: (signal) => this._handleSignal(signal),
      });
      await this.signaling.connect({
        roomId: this.roomId,
        secretKey: this.secretKey,
      });
      await this._initiateOffer();
    } catch {
      if (!this.hasConnectedOnce || manual) {
        this._clearFallbackTimer();
        this._setStatus('local_fallback');
        if (manual) this.onRetryFailed();
      }
    }
  }

  /**
   * Reconnects from `local_fallback` (Modo local) or forces an immediate
   * reconnect attempt while in `reconnecting`.
   *
   * Optionally converts any dishes marked offline in `localSelections` into
   * declarative `SET_CLAIM` entries in `pendingActions` so they sync cleanly
   * upon `JOIN`.
   */
  async retryConnection({ localSelections = null, billItems = null } = {}) {
    if (this.disposed || !this.secretKey) return;

    if (localSelections && typeof localSelections === 'object') {
      this._queueLocalSelectionsForSync(localSelections, billItems || []);
    }

    if (this.status === 'reconnecting') {
      this.reconnectAttempt = 0;
      this._clearReconnectTimer();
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
        await this._initiateOffer();
        this._scheduleNextReconnectAttempt();
      } catch {
        this._scheduleNextReconnectAttempt();
      }
      return;
    }

    await this.start({ timeoutMs: this.manualRetryTimeoutMs, manual: true });
  }

  /**
   * Lets a guest manually drop out of `reconnecting` into `local_fallback`
   * while remaining able to reconnect later at any moment.
   */
  enterLocalMode() {
    this._clearFallbackTimer();
    this._clearReconnectTimer();
    this._stopHeartbeat();
    this._cleanupTransport();
    this.signaling?.disconnect();
    this.hasConnectedOnce = false;
    this._setStatus('local_fallback');
  }

  /**
   * Called when the browser tab becomes visible or regains network access.
   */
  onEnvironmentWake() {
    if (this.disposed) return;
    if (this.status === 'reconnecting') {
      this.retryConnection();
    } else if (this.status === 'live' && this.isChannelOpen()) {
      // Immediately probe Host so stale suspended channels are detected fast.
      this._sendRaw({ type: 'PING', ts: this.nowFn() });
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

  isChannelOpen() {
    return Boolean(this.dc && this.dc.readyState === 'open');
  }

  dispose() {
    this.disposed = true;
    this._clearFallbackTimer();
    this._clearReconnectTimer();
    this._stopHeartbeat();
    this._cleanupTransport();
    this.signaling?.disconnect();
  }

  _queueLocalSelectionsForSync(localSelections, billItems) {
    const itemById = new Map(billItems.map((i) => [i.id, i]));
    const existingPendingByItem = new Set(
      (this.session.pendingActions || []).map((a) => a.itemId),
    );
    const additions = [];

    for (const [itemId, sel] of Object.entries(localSelections)) {
      if (!sel || existingPendingByItem.has(itemId)) continue;
      const item = itemById.get(itemId);
      const isPerUnit = item && item.mode === 'perUnit' && item.qty > 1;
      const shares =
        sel.mode === 'units'
          ? Math.max(1, Math.trunc(sel.units || 1))
          : isPerUnit
            ? 1
            : Math.max(1, Math.trunc(sel.numerator || 1));

      additions.push({
        type: 'SET_CLAIM',
        actionId: generateClientId(),
        itemId,
        selected: true,
        shares,
      });
    }

    if (additions.length > 0) {
      this.session.pendingActions = [
        ...(this.session.pendingActions || []),
        ...additions,
      ];
      this.onSessionMutated(this.session);
    }
  }

  async _initiateOffer() {
    this._cleanupTransport();
    this.peerId = `g_${generateClientId().slice(0, 12)}`;
    this.remoteDescriptionSet = false;
    this.pendingIceCandidates = [];

    const pc = this.peerConnectionFactory(RTC_CONFIG);
    this.pc = pc;

    const dc = pc.createDataChannel('amitas', { ordered: true });
    this.dc = dc;

    dc.onopen = () => {
      this._clearFallbackTimer();
      this._clearReconnectTimer();
      this.hasConnectedOnce = true;
      this.reconnectAttempt = 0;
      this.lastActivityAt = this.nowFn();

      // Disconnect from Nostr relays once direct P2P DataChannel is open!
      this.signaling?.disconnect();
      this._setStatus('live');
      this._startHeartbeat();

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
      this.lastActivityAt = this.nowFn();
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

  _startHeartbeat() {
    this._stopHeartbeat();
    this.lastActivityAt = this.nowFn();
    this.heartbeatTimer = this.setIntervalFn(() => {
      if (!this.isChannelOpen()) return;
      const elapsed = this.nowFn() - this.lastActivityAt;
      if (elapsed > this.heartbeatZombieMs) {
        // Host froze in background without sending clean SCTP close -> switch
        // promptly to active reconnect mode!
        this._enterHostReconnectMode();
        return;
      }
      this._sendRaw({ type: 'PING', ts: this.nowFn() });
    }, this.heartbeatIntervalMs);
  }

  _stopHeartbeat() {
    if (this.heartbeatTimer !== null) {
      this.clearIntervalFn(this.heartbeatTimer);
      this.heartbeatTimer = null;
    }
  }

  async _enterHostReconnectMode() {
    if (this.status === 'reconnecting' || this.disposed) return;
    this._stopHeartbeat();
    this._clearFallbackTimer();
    this._setStatus('reconnecting');
    this._cleanupTransport();
    this.reconnectAttempt = 0;

    // Reconnect Nostr relays AND actively initiate a fresh OFFER (rather than
    // only waiting passively for HOST_RESUMED which may have already fired!).
    try {
      this.signaling?.disconnect();
      this.signaling = this.signalingFactory({
        onSignal: (signal) => this._handleSignal(signal),
      });
      await this.signaling.connect({
        roomId: this.roomId,
        secretKey: this.secretKey,
      });
      if (this.status === 'reconnecting' && !this.disposed) {
        await this._initiateOffer();
        this._scheduleNextReconnectAttempt();
      }
    } catch {
      this._scheduleNextReconnectAttempt();
    }
  }

  _scheduleNextReconnectAttempt() {
    this._clearReconnectTimer();
    if (this.status !== 'reconnecting' || this.disposed) return;

    const delays = [4000, 6000, 8000, 10000];
    const delayMs = delays[Math.min(this.reconnectAttempt, delays.length - 1)];
    this.reconnectAttempt += 1;

    this.reconnectRetryTimer = this.setTimeoutFn(async () => {
      if (this.status !== 'reconnecting' || this.disposed) return;
      try {
        await this._initiateOffer();
      } catch {
        // Keep retrying smoothly.
      }
      this._scheduleNextReconnectAttempt();
    }, delayMs);
  }

  _clearReconnectTimer() {
    if (this.reconnectRetryTimer !== null) {
      this.clearTimeoutFn(this.reconnectRetryTimer);
      this.reconnectRetryTimer = null;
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
        this.remoteDescriptionSet = true;
        for (const cand of this.pendingIceCandidates) {
          try {
            await this.pc.addIceCandidate(cand);
          } catch {
            // Ignore invalid early candidate.
          }
        }
        this.pendingIceCandidates = [];
      } catch {
        // Ignore stale answer.
      }
      return;
    }

    if (signal.s === 'ICE' && signal.to === this.peerId && this.pc) {
      if (!signal.candidate) return;
      if (!this.remoteDescriptionSet) {
        this.pendingIceCandidates.push(signal.candidate);
        return;
      }
      try {
        await this.pc.addIceCandidate(signal.candidate);
      } catch {
        // Ignore stale ICE candidates.
      }
      return;
    }

    if (signal.s === 'HOST_RESUMED') {
      const epoch = Number(signal.epoch || 0);
      if (epoch > this.lastResumeEpoch) {
        this.lastResumeEpoch = epoch;
        const canReoffer =
          !this.isChannelOpen() &&
          (this.status === 'reconnecting' ||
            (this.status === 'connecting' && !this.remoteDescriptionSet));
        if (canReoffer) {
          this.reconnectAttempt = 0;
          await this._initiateOffer();
          if (this.status === 'reconnecting') {
            this._scheduleNextReconnectAttempt();
          }
        }
      }
    }
  }

  _handleDataChannelMessage(rawData) {
    if (typeof rawData !== 'string') return;
    try {
      const msg = JSON.parse(rawData);
      if (!msg || typeof msg !== 'object') return;

      if (msg.type === 'PING') {
        this._sendRaw({ type: 'PONG', ts: msg.ts });
        return;
      }
      if (msg.type === 'PONG') {
        return;
      }

      if (msg.type === 'STATE_SYNC') {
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
      // Handled on channel close / heartbeat.
    }
  }

  _cleanupTransport() {
    this.remoteDescriptionSet = false;
    this.pendingIceCandidates = [];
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
