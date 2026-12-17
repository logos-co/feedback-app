// node --test tests/ : copy.js, what the view says for the state feedback_core reports. The wording
// cases come from net.test.mjs and rln.test.mjs (feedback_ui <= 0.2.7); the decisions behind them
// moved to feedback_core (its tests/logic_test.cpp and tests/engine_test.cpp).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const src = readFileSync(new URL('../src/qml/copy.js', import.meta.url), 'utf8').replace(/^\.pragma library\s*$/m, '');
const box = {};
vm.runInNewContext(src + '\nthis.C = { pill, bannerText, refusalText, waitNote, savedNote, refusedText, sendStateText, nodeNote, deliveredText };', box);
const C = box.C;
const j = (o) => JSON.parse(JSON.stringify(o)); // objects from the vm sandbox have another prototype

test('pill: checking first, then the honest state', () => {
	assert.deepEqual(j(C.pill('checking', 'unknown', true)), { text: 'Checking delivery…', tone: 'neutral' });
	assert.deepEqual(j(C.pill('checking', 'connected', true)), { text: 'Checking delivery…', tone: 'neutral' });
	assert.deepEqual(j(C.pill('ok', 'connected', true)), { text: 'Delivery connected', tone: 'success' });
	assert.deepEqual(j(C.pill('ok', 'disconnected', true)), { text: 'Delivery reconnecting…', tone: 'warning' });
	assert.deepEqual(j(C.pill('wrongNetwork', 'connected', true)), { text: "Can't send", tone: 'error' });
	assert.deepEqual(j(C.pill('unreachable', 'unknown', true)), { text: "Can't send", tone: 'error' });
});

test('pill: feedback_core not answering is unknown, never "connected" (G8)', () => {
	assert.deepEqual(j(C.pill('ok', 'connected', false)), { text: 'Checking delivery…', tone: 'neutral' });
	assert.deepEqual(j(C.pill(undefined, undefined, false)), { text: 'Checking delivery…', tone: 'neutral' });
});

test('banner: what to do, and no restart advice once a restart did not help (#6)', () => {
	assert.match(C.bannerText('wrongNetwork', false), /different network.*Close that app, quit Basecamp, start it again and open Feedback first/);
	assert.match(C.bannerText('unreachable', false), /isn't answering.*quit Basecamp, start it again and open Feedback first/);
	assert.doesNotMatch(C.bannerText('wrongNetwork', true), /start it again|Restart Basecamp/);
	assert.match(C.bannerText('wrongNetwork', true), /after a restart.*Your feedback is saved/);
	assert.equal(C.bannerText('ok', false), null);
	assert.equal(C.bannerText('checking', false), null);
});

test('refused or failed send, in plain words', () => {
	assert.match(C.refusalText('rln', 'NotPropagated: Unable to send within the delivery window'), /getting this Basecamp ready.*RLN membership.*saved and will send by itself/);
	assert.match(C.refusalText('rate', 'rate limit exceeded'), /sending limit.*saved/);
	assert.match(C.refusalText('notConnected', 'node is not started'), /isn't connected.*saved/);
	assert.match(C.refusalText('other', 'something odd'), /couldn't send it \(something odd\).*saved and will retry/);
	assert.match(C.refusalText('other', ''), /^Messaging couldn't send it\. Your feedback is saved/);
});

test('saved note: network first, then RLN, then the refusal, then the queue', () => {
	assert.match(C.savedNote({ network: 'wrongNetwork', rln: 'notActive', refusal: { kind: 'rln' } }), /different network/);
	assert.match(C.savedNote({ network: 'ok', rln: 'notActive', refusal: { kind: 'rate' } }), /once this Basecamp has a messaging membership/);
	assert.match(C.savedNote({ network: 'ok', rln: 'active', refusal: { kind: 'rate' } }), /sending limit/);
	assert.equal(C.savedNote({ network: 'ok', rln: 'unknown', queued: 2 }), 'Saved. It will send when messaging is ready (2 queued).');
	assert.match(C.savedNote({}), /Saved\. It will send when messaging is ready \(0 queued\)/);
});

test('wait note only when the membership is read and missing', () => {
	assert.ok(C.waitNote('notActive').includes('once this Basecamp has a messaging membership'));
	for (const s of ['active', 'unknown', 'off', undefined]) assert.equal(C.waitNote(s), null, String(s));
});

test('a response feedback_core refused: nothing was sent, and why', () => {
	for (const c of ['unreachable', 'empty', 'bad_rating', 'too_long:title', 'too_large', 'unknown_field:x', 'unreadable'])
		assert.match(C.refusedText(c), /Nothing was sent|nothing was sent/, c);
	assert.match(C.refusedText('unknown_field:x'), /\(unknown_field:x\)/);
});

test('the confirmation line: "sent" only for a confirmed send', () => {
	assert.equal(C.sendStateText('sent'), 'Thanks, your feedback was sent.');
	for (const s of ['', 'submitting', 'sending', 'unconfirmed', 'saved', 'refused', 'sideways'])
		assert.doesNotMatch(C.sendStateText(s), /was sent/, s);
	assert.equal(C.sendStateText('unconfirmed'), 'Sent, but not confirmed yet.');
	assert.equal(C.sendStateText('saved'), 'Saved. Not sent yet.');
});

test('bringing the node up: each retry is shown, then a clear failure', () => {
	const retrying = { state: 'retrying', try: 2, tries: 5, error: 'token not recognized' };
	assert.deepEqual(j(C.pill('checking', 'unknown', true, retrying)), { text: 'Connecting (try 2 of 5)', tone: 'neutral' });
	assert.deepEqual(j(C.pill('checking', 'unknown', true, { state: 'starting', try: 3, tries: 5 })), { text: 'Connecting (try 3 of 5)', tone: 'neutral' });
	// the first try is the normal start: no count yet
	assert.deepEqual(j(C.pill('checking', 'unknown', true, { state: 'starting', try: 1, tries: 5 })), { text: 'Checking delivery…', tone: 'neutral' });
	assert.equal(C.nodeNote(retrying), 'Connecting to the delivery network (try 2 of 5).');
	assert.equal(C.nodeNote({ state: 'starting', try: 1, tries: 5 }), null);
	for (const s of ['up', 'adopted', 'failed', undefined]) assert.equal(C.nodeNote({ state: s, try: 5, tries: 5 }), null, String(s));
	const failed = { state: 'failed', try: 5, tries: 5, error: "call to 'delivery_module' rejected: token not recognized" };
	assert.deepEqual(j(C.pill('checking', 'unknown', true, failed)), { text: "Can't send", tone: 'error' });
	assert.match(C.bannerText('checking', false, failed), /didn't start after 5 tries.*Quit Basecamp, start it again and open Feedback.*Your feedback is saved/);
	assert.match(C.savedNote({ network: 'checking', node: failed }), /didn't start after 5 tries/);
	// an older feedback_core without `node`: unchanged
	assert.deepEqual(j(C.pill('ok', 'connected', true, undefined)), { text: 'Delivery connected', tone: 'success' });
	assert.equal(C.bannerText('ok', false, undefined), null);
});

test('the sent screen says what happened to this response', () => {
	assert.equal(C.deliveredText('sent'), 'Delivered. The messaging network confirmed it.');
	for (const s of ['', 'submitting', 'sending', 'unconfirmed', 'saved', 'refused']) assert.equal(C.deliveredText(s), null, s);
});

test('no em dashes in anything shown', () => {
	const shown = readFileSync(new URL('../src/qml/copy.js', import.meta.url), 'utf8').split('\n').filter((l) => !l.trim().startsWith('//'));
	assert.ok(!shown.join('\n').includes('—'));
});
