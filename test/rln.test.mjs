// node --test test/  : rln.js, whether the Messaging RLN membership is active.
// Fixtures under test/fixtures are real answers read from a logosctl node on Testnet v0.4
// (delivery_module 0.4.0, rln_module 0.20.0) on 2026-12-06.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const src = readFileSync(new URL('../rln.js', import.meta.url), 'utf8').replace(/^\.pragma library\s*$/m, '');
const box = {};
vm.runInNewContext(src + '\nthis.R = { stateObject, scope, statusBeforeQuery, membershipAnswer, statusFromMembership, waitNote, ACTIVE, NOT_ACTIVE, UNKNOWN, OFF };', box);
const R = box.R;
const j = (o) => (o === null || o === undefined ? o : JSON.parse(JSON.stringify(o))); // vm objects have another prototype
const fixture = (n) => readFileSync(new URL('./fixtures/' + n, import.meta.url), 'utf8').trim();
const RELAY = 'logos:testnet:e72240617cdefc92c4f7ec302bbc0127e74ea426ec5680fcea4ba3058071c834';

test('rlnState: the Messaging registry comes from the node', () => {
	const ready = j(R.stateObject(fixture('miner-rlnState.json')));
	const s = j(R.scope(ready));
	assert.equal(s.registryId, RELAY);
	assert.equal(s.rlnIdentifier, '5e269b6a19fce081f5808b13442dcbc3522197638dd38df5a28bc4e55236b977');
	assert.equal(R.statusBeforeQuery(ready, true), null); // ask
	// rlnState as the host hands it: an object, or JSON text; junk is {}
	assert.deepEqual(j(R.stateObject(ready)), ready);
	assert.deepEqual(j(R.stateObject('not json')), {});
	assert.deepEqual(j(R.stateObject(null)), {});
});

test('rlnState not Ready: never guess', () => {
	const ready = j(R.stateObject(fixture('miner-rlnState.json')));
	assert.equal(R.statusBeforeQuery(ready, false), R.UNKNOWN); // no node: stale state doesn't count
	assert.equal(R.statusBeforeQuery({ state: 'Initializing' }, true), R.UNKNOWN);
	assert.equal(R.statusBeforeQuery({ state: 'Failed', message: 'x' }, true), R.UNKNOWN);
	assert.equal(R.statusBeforeQuery({ state: 'Sideways' }, true), R.UNKNOWN);
	assert.equal(R.statusBeforeQuery({ state: 'Disabled' }, true), R.OFF);
	assert.equal(R.statusBeforeQuery({ state: 'Ready' }, true), R.UNKNOWN); // names no registry
});

test('membership: active, not active, unknown', () => {
	assert.equal(R.statusFromMembership(fixture('miner-messaging-active.json')), R.ACTIVE);
	for (const s of ['pending', 'failed', 'expired', 'erased', 'unknown'])
		assert.equal(R.statusFromMembership(`{"state":"${s}"}`), R.NOT_ACTIVE, s);
	// still being got, or waiting for funds: not active yet
	assert.equal(R.statusFromMembership('{"state":"unknown","provisioning":{"step":"delegating"}}'), R.NOT_ACTIVE);
	assert.equal(R.statusFromMembership('{"state":"unknown","provisioning":{"step":"awaiting_funding"}}'), R.NOT_ACTIVE);
	for (const a of ['', 'not json', '[1,2]', '{"state":"sideways"}', '{"error":{"class":"not_ready","kind":"locked"}}'])
		assert.equal(R.statusFromMembership(a), R.UNKNOWN, a);
});

test('the bridge answer: a string, an error payload, or a wrapper', () => {
	const active = fixture('miner-messaging-active.json');
	assert.equal(j(R.membershipAnswer(JSON.stringify(active))).answer, active);
	assert.equal(j(R.membershipAnswer('{"error":"timeout","method":"get_membership_state","module":"rln_module"}')).error, 'timeout');
	assert.equal(j(R.membershipAnswer('{"error":"Module not reachable yet","message":"still not reachable"}')).error, 'Module not reachable yet (still not reachable)');
	assert.equal(j(R.membershipAnswer('{"success":true,"value":"{\\"state\\":\\"active\\"}","error":null}')).answer, '{"state":"active"}');
	assert.equal(j(R.membershipAnswer('{"success":false,"value":null,"error":"boom"}')).error, 'boom');
	assert.equal(j(R.membershipAnswer('garbage')).error, 'unreadable answer');
	// the in-band rln error object is an answer, not a call failure, and reads as unknown
	assert.equal(R.statusFromMembership(j(R.membershipAnswer('{"error":{"class":"not_ready","kind":"locked"}}')).answer), R.UNKNOWN);
});

test('wait note only when the membership is read and missing', () => {
	assert.ok(R.waitNote(R.NOT_ACTIVE).includes('once this Basecamp has a messaging membership'));
	for (const s of [R.ACTIVE, R.UNKNOWN, R.OFF]) assert.equal(R.waitNote(s), null, s);
});

test('no em dashes in anything shown', () => {
	const shown = readFileSync(new URL('../rln.js', import.meta.url), 'utf8').split('\n').filter((l) => !l.trim().startsWith('//'));
	assert.ok(!shown.join('\n').includes('—'));
});
