.pragma library
// Whether this Basecamp's Messaging RLN membership is active, from the node's two answers. Feedback
// only needs that much: when it isn't, a NO RLN badge in the header opens a short explanation with a
// way into the RLN Membership app (rln_ui, through basecamp.apps.launch), which explains why and
// what to do. No Qt APIs in here
// (tested in test/rln.test.mjs). Read-only: nothing here sends, registers or funds.
//  - delivery_module.rlnState(): the node's RLN bring-up and the Messaging registry it uses;
//  - rln_module.get_membership_state(registry, identifier): the membership (logos-rln-module
//    docs/wire-binding.md).

var ACTIVE = "active"           // a live Messaging membership: sends carry an RLN proof
var NOT_ACTIVE = "notActive"    // read, and there is none yet (being got, waiting for funds, failed, expired)
var UNKNOWN = "unknown"         // not read, or an answer this app can't read: say nothing
var OFF = "off"                 // the node runs without RLN: nothing to say

function _isObj(v) { return v !== null && typeof v === "object" && !Array.isArray(v) }
function _str(o, k) { var v = o ? o[k] : undefined; return typeof v === "string" ? v : "" }

// rlnState's value as an object (it may come as JSON text). {} when unreadable.
function stateObject(v) {
    if (typeof v === "string") { try { v = JSON.parse(v) } catch (e) { return {} } }
    return _isObj(v) ? v : {}
}
// The Messaging registry/identifier pair from rlnState. Empty when the node names none.
function scope(rlnState) {
    return { registryId: _str(rlnState, "registryId"), rlnIdentifier: _str(rlnState, "rlnIdentifier") }
}

// The status when the membership can't be asked for yet; null when it should be asked for.
// nodeCreated: false when there is no delivery node yet (this app never creates one to read RLN).
function statusBeforeQuery(rlnState, nodeCreated) {
    if (!nodeCreated) return UNKNOWN
    var state = _str(rlnState, "state")
    if (state === "Disabled") return OFF
    if (state !== "Ready") return UNKNOWN
    var s = scope(rlnState)
    return s.registryId && s.rlnIdentifier ? null : UNKNOWN
}

// The bridge's answer to callModuleAsync("rln_module", "get_membership_state", …), as JSON text.
// -> {answer: <membership JSON text>} or {error: <why the call failed>}.
// get_membership_state returns a string, which the bridge serialises as a JSON string literal; a call
// that failed comes back as {"error": "<text>", …} (timeout, module not reachable, refused).
function membershipAnswer(payload) {
    var v
    try { v = JSON.parse(String(payload)) } catch (e) { return { error: "unreadable answer" } }
    if (typeof v === "string") return { answer: v }
    if (_isObj(v)) {
        if (typeof v.error === "string" && v.error) return { error: v.error + (typeof v.message === "string" && v.message ? " (" + v.message + ")" : "") }
        // a LogosResult-style wrapper
        if ("success" in v || "value" in v) {
            if (v.success === false) return { error: String(v.error || "call failed") }
            if (typeof v.value === "string") return { answer: v.value }
            if (_isObj(v.value)) return { answer: JSON.stringify(v.value) }
        }
        return { answer: JSON.stringify(v) }   // a bare membership object
    }
    return { error: "unreadable answer" }
}

// ACTIVE, NOT_ACTIVE or UNKNOWN from a membership answer (JSON text).
var NOT_ACTIVE_STATES = ["pending", "failed", "expired", "erased", "unknown"]
function statusFromMembership(answer) {
    var o
    try { o = JSON.parse(String(answer)) } catch (e) { return UNKNOWN }
    if (!_isObj(o) || _isObj(o.error)) return UNKNOWN   // tstr methods carry errors in-band
    var state = _str(o, "state")
    if (state === ACTIVE) return ACTIVE
    return NOT_ACTIVE_STATES.indexOf(state) >= 0 ? NOT_ACTIVE : UNKNOWN
}

// What a saved, unsent response says while there is no membership; null when RLN doesn't explain
// the wait (delivery's own refusal does).
function waitNote(status) {
    return status === NOT_ACTIVE
        ? "Saved. It sends by itself once this Basecamp has a messaging membership."
        : null
}
