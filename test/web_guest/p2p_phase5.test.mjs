import assert from 'node:assert/strict';
import test from 'node:test';

import {
  buildSignedNostrEvent,
  decryptSignal,
  derivePublicKeyHex,
  deriveRoomTopicHash,
  encryptSignal,
  generatePrivateKeyHex,
  signSchnorrHex,
  verifySchnorrHex,
} from '../../web_guest/crypto.js';
import { GuestP2pClient } from '../../web_guest/p2p_client.js';

function hexToBytes(hex) {
  return new Uint8Array(hex.match(/.{2}/g).map((h) => parseInt(h, 16)));
}

test('crypto.js matches official BIP-340 vector #0 and AES-256-GCM AAD auth', async () => {
  const priv0 = '0000000000000000000000000000000000000000000000000000000000000003';
  const pub0 = 'f9308a019258c31049344f85f89d5229b531c845836f99b08601f113bce036f9';
  const expectedSig0 =
    'e907831f80848d1069a5371b402410364bdf1c5f8307b0084c55f1ce2dca8215' +
    '25f66a4a85ea8b71e482a74f382d2ce5ebeee8fdb2172f477df4900d310536c0';

  assert.equal(derivePublicKeyHex(priv0), pub0);
  const zero32 = new Uint8Array(32);
  const sig = await signSchnorrHex(zero32, priv0, zero32);
  assert.equal(sig, expectedSig0);
  assert.equal(await verifySchnorrHex(zero32, pub0, sig), true);

  const priv = generatePrivateKeyHex();
  const topic = await deriveRoomTopicHash('r_1', 'key_abc');
  const cipher = await encryptSignal('{"hello":"amitas"}', 'key_abc', 'r_1');
  assert.equal(await decryptSignal(cipher, 'key_abc', 'r_1'), '{"hello":"amitas"}');
  await assert.rejects(() => decryptSignal(cipher, 'key_abc', 'wrong_room'));

  const ev = await buildSignedNostrEvent({
    privateKeyHex: priv,
    roomTopicHash: topic,
    encryptedContent: cipher,
  });
  assert.equal(ev.kind, 24071);
  assert.equal(await verifySchnorrHex(hexToBytes(ev.id), ev.pubkey, ev.sig), true);
});

function createFakeSignalingHarness() {
  const harness = {
    connected: false,
    disconnectCount: 0,
    published: [],
    onSignal: null,
    factory({ onSignal }) {
      harness.onSignal = onSignal;
      return {
        async connect() {
          harness.connected = true;
        },
        async publish(signal) {
          harness.published.push(signal);
        },
        disconnect() {
          harness.connected = false;
          harness.disconnectCount += 1;
        },
      };
    },
  };
  return harness;
}

function createFakePeerConnectionHarness() {
  const instances = [];
  const factory = () => {
    const sentMessages = [];
    const dc = {
      readyState: 'connecting',
      onopen: null,
      onmessage: null,
      onclose: null,
      send(data) {
        sentMessages.push(JSON.parse(data));
      },
      close() {
        dc.readyState = 'closed';
      },
      triggerOpen() {
        dc.readyState = 'open';
        dc.onopen?.();
      },
      triggerMessage(obj) {
        dc.onmessage?.({ data: JSON.stringify(obj) });
      },
      triggerClose() {
        dc.readyState = 'closed';
        dc.onclose?.();
      },
    };
    const pc = {
      connectionState: 'new',
      onicecandidate: null,
      onconnectionstatechange: null,
      dc,
      sentMessages,
      createDataChannel() {
        return dc;
      },
      async createOffer() {
        return { type: 'offer', sdp: 'v=0 fake-offer' };
      },
      async setLocalDescription() {},
      async setRemoteDescription() {},
      async addIceCandidate() {},
      close() {
        pc.connectionState = 'closed';
      },
    };
    instances.push(pc);
    return pc;
  };
  return { instances, factory };
}

test('GuestP2pClient falls back silently to local_fallback after 4s timeout', async () => {
  const sig = createFakeSignalingHarness();
  const rtc = createFakePeerConnectionHarness();
  const statuses = [];
  let scheduledCallback = null;
  let scheduledMs = 0;

  const client = new GuestP2pClient({
    roomId: 'room_cgnat',
    secretKey: 'secret_k',
    session: {
      clientId: 'client-1',
      name: 'Ana',
      colorIndex: 0,
      pendingActions: [],
    },
    onStatusChange: (s) => statuses.push(s),
    signalingFactory: (opts) => sig.factory(opts),
    peerConnectionFactory: rtc.factory,
    setTimeoutFn: (fn, ms) => {
      scheduledCallback = fn;
      scheduledMs = ms;
      return 1;
    },
    clearTimeoutFn: () => {},
  });

  await client.start();
  assert.equal(scheduledMs, 4000);
  assert.equal(client.status, 'connecting');
  assert.equal(sig.published[0].s, 'OFFER');

  // Simulate 4-second CGNAT timeout firing without answer
  scheduledCallback();
  assert.equal(client.status, 'local_fallback');
  assert.equal(sig.connected, false);
  assert.deepEqual(statuses, ['connecting', 'local_fallback']);
});

test('GuestP2pClient disconnects relays on open, queues pendingActions, and recovers on HOST_RESUMED', async () => {
  const sig = createFakeSignalingHarness();
  const rtc = createFakePeerConnectionHarness();
  const statuses = [];
  const syncs = [];
  let lockReceived = null;

  const session = {
    clientId: 'client-uuid-brais',
    name: 'Brais',
    colorIndex: 2,
    pendingActions: [],
  };

  const client = new GuestP2pClient({
    roomId: 'room_live',
    secretKey: 'secret_live',
    session,
    onStatusChange: (s) => statuses.push(s),
    onStateSync: (m) => syncs.push(m),
    onLockChanged: (locked) => {
      lockReceived = locked;
    },
    signalingFactory: (opts) => sig.factory(opts),
    peerConnectionFactory: rtc.factory,
    setTimeoutFn: () => 1,
    clearTimeoutFn: () => {},
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
  });

  await client.start();
  const firstPc = rtc.instances[0];
  firstPc.dc.triggerOpen();

  // 1. Disconnected Nostr relays immediately once DataChannel opened & sent JOIN
  assert.equal(client.status, 'live');
  assert.equal(sig.connected, false);
  assert.equal(firstPc.sentMessages[0].type, 'JOIN');
  assert.equal(firstPc.sentMessages[0].clientId, 'client-uuid-brais');

  // 2. Host switches to WhatsApp -> channel closes -> status 'reconnecting'
  //    and proactively sends a fresh OFFER over reconnected Nostr relays!
  firstPc.dc.triggerClose();
  await Promise.resolve();
  await Promise.resolve();
  assert.equal(client.status, 'reconnecting');
  assert.equal(sig.connected, true);

  // 3. Optimistic UI: guest taps dish while waiting -> queued in pendingActions
  const queued = client.sendDeclarativeClaim({
    itemId: 'i_4',
    selected: true,
    shares: 1,
  });
  assert.equal(queued.type, 'SET_CLAIM');
  assert.equal(session.pendingActions.length, 1);

  // 4. Host resumes from WhatsApp & broadcasts encrypted HOST_RESUMED
  const countBeforeResume = rtc.instances.length;
  await sig.onSignal({ s: 'HOST_RESUMED', epoch: 1 });
  assert.equal(rtc.instances.length, countBeforeResume + 1);
  const latestPc = rtc.instances.at(-1);
  latestPc.dc.triggerOpen();

  // 5. Re-JOIN carries pendingActions & drains them upon STATE_SYNC ACK
  const rejoinMsg = latestPc.sentMessages[0];
  assert.equal(rejoinMsg.type, 'JOIN');
  assert.equal(rejoinMsg.pendingActions.length, 1);
  assert.equal(rejoinMsg.pendingActions[0].actionId, queued.actionId);

  latestPc.dc.triggerMessage({
    type: 'STATE_SYNC',
    seq: 5,
    yourPublicId: 'p_2',
    ackedActionIds: [queued.actionId],
    bill: { title: 'Pulpería', isLocked: false, items: [], participants: [], claims: [] },
  });
  assert.equal(session.pendingActions.length, 0);
  assert.equal(syncs.length, 1);

  // 6. LOCK_BILL & CLAIM_PROFILE
  latestPc.dc.triggerMessage({ type: 'LOCK_BILL', locked: true });
  assert.equal(lockReceived, true);

  client.sendClaimProfile('p_2');
  const claimProfileMsg = latestPc.sentMessages.at(-1);
  assert.equal(claimProfileMsg.type, 'CLAIM_PROFILE');
  assert.equal(claimProfileMsg.targetPublicId, 'p_2');

  assert.deepEqual(statuses, ['connecting', 'live', 'reconnecting', 'live']);
  client.dispose();
});

test('GuestP2pClient reconnects from local_fallback and syncs offline local selections', async () => {
  const sig = createFakeSignalingHarness();
  const rtc = createFakePeerConnectionHarness();
  let scheduledFallback = null;

  const session = {
    clientId: 'client-local-1',
    name: 'Carmen',
    colorIndex: 3,
    pendingActions: [],
  };

  const client = new GuestP2pClient({
    roomId: 'room_local_retry',
    secretKey: 'secret_retry',
    session,
    signalingFactory: (opts) => sig.factory(opts),
    peerConnectionFactory: rtc.factory,
    setTimeoutFn: (fn) => {
      scheduledFallback = fn;
      return 1;
    },
    clearTimeoutFn: () => {},
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
  });

  // Initial connect times out -> silent local_fallback
  await client.start();
  scheduledFallback();
  assert.equal(client.status, 'local_fallback');

  // Guest marks 2 dishes while in Modo local, then taps "Conectar"
  await client.retryConnection({
    localSelections: {
      i_1: { mode: 'fraction', numerator: 1, denominator: 2 },
      i_2: { mode: 'units', units: 2 },
    },
    billItems: [
      { id: 'i_1', mode: 'shared', qty: 1 },
      { id: 'i_2', mode: 'perUnit', qty: 4 },
    ],
  });

  assert.equal(client.status, 'connecting');
  assert.equal(session.pendingActions.length, 2);

  // Host answers & WebRTC channel opens -> JOIN carries both local selections!
  const retryPc = rtc.instances.at(-1);
  retryPc.dc.triggerOpen();

  assert.equal(client.status, 'live');
  const join = retryPc.sentMessages[0];
  assert.equal(join.type, 'JOIN');
  assert.equal(join.pendingActions.length, 2);
  assert.equal(join.pendingActions[0].itemId, 'i_1');
  assert.equal(join.pendingActions[0].shares, 1);
  assert.equal(join.pendingActions[1].itemId, 'i_2');
  assert.equal(join.pendingActions[1].shares, 2);

  client.dispose();
});

test('GuestP2pClient detects zombie suspended Host via heartbeat and proactively reconnects', async () => {
  const sig = createFakeSignalingHarness();
  const rtc = createFakePeerConnectionHarness();
  let fakeNow = 1000;
  let heartbeatCb = null;

  const client = new GuestP2pClient({
    roomId: 'room_zombie',
    secretKey: 'secret_zombie',
    session: {
      clientId: 'client-z',
      name: 'Diego',
      colorIndex: 1,
      pendingActions: [],
    },
    signalingFactory: (opts) => sig.factory(opts),
    peerConnectionFactory: rtc.factory,
    setTimeoutFn: () => 1,
    clearTimeoutFn: () => {},
    setIntervalFn: (fn) => {
      heartbeatCb = fn;
      return 1;
    },
    clearIntervalFn: () => {},
    nowFn: () => fakeNow,
  });

  await client.start();
  const pc1 = rtc.instances[0];
  pc1.dc.triggerOpen();
  assert.equal(client.status, 'live');

  // Tick at +4s sends PING while healthy
  fakeNow = 5000;
  heartbeatCb();
  assert.equal(pc1.sentMessages.at(-1).type, 'PING');

  // Host freezes in another app -> no PONG for 12s -> zombie detected!
  fakeNow = 13000;
  heartbeatCb();
  await Promise.resolve();
  await Promise.resolve();

  assert.equal(client.status, 'reconnecting');
  assert.equal(sig.connected, true);
  // Proactively created a fresh OFFER without waiting passively for HOST_RESUMED
  assert.equal(rtc.instances.length, 2);
  assert.equal(sig.published.at(-1).s, 'OFFER');

  // Guest can also switch to local mode manually and reconnect back later
  client.enterLocalMode();
  assert.equal(client.status, 'local_fallback');
  assert.equal(sig.connected, false);

  client.dispose();
});
