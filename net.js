.pragma library
// Network logic for feedback_ui, kept out of Main.qml so it can be tested without a Basecamp
// (test/net.test.mjs). No Qt APIs in here.

// Two delivery_module generations, two node configs (#24).
//
// delivery_module >= 0.4 (Testnet v0.4, Basecamp 0.4.x): the plain "logos.test" preset. It carries the
// REDEPLOYED fleet (new peer ids, so the entry nodes below are dead there) and turns relay + Mix RLN on.
// RLN stays on: rln_module gets this node a membership from the network's allocator by itself (no
// wallet, a few minutes the first time), and until then delivery can't send. Same as Booth
// (xAlisher/booth-basecamp#98) and Receiver (xAlisher/receiver-basecamp#116).
//
// delivery_module 0.3.x: logos.test WITHOUT the preset name: 0.3 turns its RLN send gate on for the
// preset NAME "logos.test" only (src/rln_presets.cpp), so the network is spelled out instead. Mirrors
// logos-delivery's LogosTestConf of that time. #2
var TESTNET_CLUSTER = 2
var ENTRY_NODES = [
    "/dns4/node-01.do-ams3.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmQ9X2xDfPG3uL77V9piYDhjq14JhKCtcmNYsTMKNqrKCj",
    "/dns4/node-02.do-ams3.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmB8NYprrfQrgWVzsJtYWkfjsXbmJEGNMG6othXsQ53BwG",
    "/dns4/node-01.gc-us-central1-a.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmF8WtwGPmeGHgYAX2277jHgy5cW9F7zsB8EqUjBZQAZQ3",
    "/dns4/node-02.gc-us-central1-a.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmUuXhUW9bdJpzN1kfDziFiUZo4bszTk66cvr7uuyCHXR7",
    "/dns4/node-01.ac-cn-hongkong-c.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmL3oU95jh1BZHozn3uNhx8HEneirgr8M1jEAapzXGDqRF",
    "/dns4/node-02.ac-cn-hongkong-c.logos.test.status.im/tcp/30303/p2p/16Uiu2HAm28CoBZjpyxsanC8tQpbvZ7bZJnVYuB1EgFzb571qpWsV"
]

// gen: 4 = delivery_module >= 0.4, 3 = 0.3.x
function nodeConfig(gen) {
    if (gen === 3)
        return JSON.stringify({
            logLevel: "ERROR", mode: "Core", relay: true, tcpPort: 0, discv5UdpPort: 0,
            preset: "", clusterId: TESTNET_CLUSTER, numShardsInNetwork: 8, maxMessageSize: "150KiB",
            discv5Discovery: true, enableKadDiscovery: true, reliabilityEnabled: true,
            entryNodes: ENTRY_NODES
        })
    return JSON.stringify({ logLevel: "ERROR", mode: "Core", relay: true, tcpPort: 0, discv5UdpPort: 0, preset: "logos.test" })
}

// ---- which delivery_module is installed ----
// A pure-QML app can't read delivery_module/manifest.json (the 0.4 sandbox allows its own dir only),
// so ask the module. getLocalMixPeerRecord exists only from 0.4 on; before createNode it answers
// "Context not initialized" (with a node, a record or a Mix error). On 0.3.x the host has no such
// method and the call comes back empty or "not found". Anything unclear counts as 0.4, the version
// current Basecamps ship. probe = Net.unwrap(<the call's answer>).
function deliveryGenFromProbe(probe) {
    if (!probe) return 4
    var e = String(probe.error || "").toLowerCase()
    if (probe.ok && probe.value !== null && probe.value !== undefined && probe.value !== "") return 4
    if (e.indexOf("context not initialized") >= 0) return 4
    if (e === "" || e === "no answer") return 3
    if (/not found|unknown method|no such method|no method|not exist|invalid method|not callable|not invokable/.test(e)) return 3
    return 4
}
// After createNode: the node info ids were renamed in 0.4 ("ENR", "PeerId"; 0.3: "MyENR", "MyPeerId").
// ids = the getAvailableNodeInfoIDs value (array, or its JSON text). -> 4 | 3 | 0 (can't tell)
function deliveryGenFromInfoIds(ids) {
    var a = ids
    if (typeof a === "string") { try { a = JSON.parse(a) } catch (e) { a = [] } }
    if (!a || typeof a.indexOf !== "function") return 0
    if (a.indexOf("ENR") >= 0 || a.indexOf("PeerId") >= 0) return 4
    if (a.indexOf("MyENR") >= 0 || a.indexOf("MyPeerId") >= 0) return 3
    return 0
}
function enrInfoId(gen) { return gen === 3 ? "MyENR" : "ENR" }
function peerInfoId(gen) { return gen === 3 ? "MyPeerId" : "PeerId" }

// A module call's answer, as Main.qml's callMod returns it, in any shape a Basecamp build uses:
// {success, value, error}; that object under "result"; {"result": <bare value>}; a bare value; or
// {_raw} when it wasn't JSON. Returns {ok, value, error}. (0.3.2 and the newer builds differ.)
function isResultObj(o) { return o !== null && typeof o === "object" && ("success" in o || "value" in o || "error" in o) }
function unwrap(r) {
    if (r === null || r === undefined) return { ok: false, value: null, error: "no answer" }
    if (typeof r !== "object") return { ok: true, value: r, error: "" }
    if ("_raw" in r) return { ok: true, value: r._raw, error: "" }
    var x = r
    if (!isResultObj(x) && ("result" in x)) {
        if (isResultObj(x.result)) x = x.result
        else return { ok: true, value: x.result, error: "" }
    }
    if (!isResultObj(x)) return { ok: true, value: x, error: "" }
    var err = x.error ? String(x.error) : ""
    var ok = x.success === undefined ? !err : (x.success === true && !err)
    return { ok: ok, value: x.value !== undefined ? x.value : null, error: err }
}

// createNode refused because another module created the node first.
function isAlreadyInitialized(err) {
    return String(err || "").toLowerCase().indexOf("already initialized") >= 0
}

// ---- ENR -> cluster ----
// The ENR's "rs" (relay sharding) entry is a 2-byte cluster id, a 1-byte count, then 2-byte shards.
var B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
function b64urlBytes(s) {
    s = String(s).replace(/-/g, "+").replace(/_/g, "/").replace(/=+$/, "")
    var out = [], val = 0, bits = 0
    for (var i = 0; i < s.length; i++) {
        var c = B64.indexOf(s.charAt(i))
        if (c < 0) return null
        val = (val << 6) | c; bits += 6
        if (bits >= 8) { bits -= 8; out.push((val >> bits) & 0xff) }
    }
    return out
}
// Minimal RLP: returns [item, nextIndex]; item is a byte array or an array of items.
function rlp(d, i) {
    var p = d[i]
    if (p === undefined) throw "rlp: out of range"
    if (p < 0x80) return [[p], i + 1]
    if (p < 0xb8) { var l = p - 0x80; return [d.slice(i + 1, i + 1 + l), i + 1 + l] }
    if (p < 0xc0) { var ll = p - 0xb7, L = num(d.slice(i + 1, i + 1 + ll)), s = i + 1 + ll; return [d.slice(s, s + L), s + L] }
    var len, start
    if (p < 0xf8) { len = p - 0xc0; start = i + 1 }
    else { var ll2 = p - 0xf7; len = num(d.slice(i + 1, i + 1 + ll2)); start = i + 1 + ll2 }
    var items = [], j = start
    while (j < start + len) { var r = rlp(d, j); items.push(r[0]); j = r[1] }
    return [items, start + len]
}
function num(bytes) { var n = 0; for (var i = 0; i < bytes.length; i++) n = n * 256 + bytes[i]; return n }
function str(bytes) { var s = ""; for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]); return s }

// "enr:-K24…" -> cluster id, or -1 when it can't be read.
function clusterFromEnr(enr) {
    try {
        enr = String(enr || "")
        if (enr.indexOf("enr:") !== 0) return -1
        var bytes = b64urlBytes(enr.slice(4))
        if (!bytes) return -1
        var rec = rlp(bytes, 0)[0]
        for (var k = 2; k + 1 < rec.length; k += 2) {
            if (str(rec[k]) === "rs") { var rs = rec[k + 1]; return rs.length >= 2 ? num(rs.slice(0, 2)) : -1 }
        }
    } catch (e) {}
    return -1
}

// ---- rlnState -> gated? ----
// rlnState answers {state, message, …}: "Disabled" = no send gate. Anything else (Initializing,
// Ready, Failed) means the node was started RLN-on; "Ready" does not prove a membership. #4
function rlnStateName(v) {
    if (v && typeof v === "object") return String(v.state || "")
    return String(v || "")
}
function rlnGated(state) { return state !== "" && state !== "Disabled" }

// ---- the node, classified ----
// facts: {gen, adopted, cluster, rln, unconfirmed}
//   gen         : 4 = delivery >= 0.4 (every logos.test node runs RLN; a membership comes by itself,
//                 so RLN on is normal and a send that can't go yet is refused or fails, see refusalText)
//   adopted     : createNode said "already initialized" (another app owns the node's config)
//   cluster     : from the ENR (-1 unknown)
//   rln         : rlnState name ("" unknown)
//   confirmed   : delivery confirmed one of our sends on this node (so it does send, e.g. a membership)
//   noAnswer    : delivery hasn't answered a status call for a while (crashed, or never started)
// -> "ok" | "checking" | "wrongNetwork" | "rlnBlocked" | "unreachable"
// An RLN-gated node another app created is reported at once, before any send: without a membership
// (there is no self-serve one yet) every send would stall silently.
function classify(f) {
    if (f.noAnswer) return "unreachable"
    if (f.cluster === undefined || f.cluster < 0) return "checking"
    if (f.cluster !== TESTNET_CLUSTER) return "wrongNetwork"
    if (f.adopted && f.gen !== 4) {
        if (f.rln === undefined || f.rln === "") return "checking"
        if (rlnGated(f.rln) && !f.confirmed) return "rlnBlocked"
    }
    return "ok"
}

function canSend(netState) { return netState === "ok" }

// The user restarted as we advised, and another app still started messaging first (#6).
// A Basecamp process creates its node once, with a fresh peer id; reopening Feedback in the same
// process sees the same node. So: advised on one node, blocked again on a different one = a loop,
// e.g. once Basecamp starts delivery at launch (logos-co/logos-basecamp#275).
function isLoop(advisedPeer, currentPeer) {
    return !!advisedPeer && !!currentPeer && advisedPeer !== currentPeer
}

// What we tell the user (null = nothing to say). afterRestart: restarting already didn't help.
function bannerText(netState, afterRestart) {
    if (netState === "wrongNetwork")
        return afterRestart
            ? "Messaging is on a different network again after a restart: another app starts it before Feedback can. Feedback can't send from this Basecamp for now. Your feedback is saved."
            : "Another app (for example Chat) started messaging on a different network, so Feedback can't reach the testnet. Close that app, quit Basecamp, start it again and open Feedback first. Your feedback is saved and will send then."
    if (netState === "unreachable")
        return "Messaging isn't answering. If another app (for example Chat) started it, it may have stopped. Close that app, quit Basecamp, start it again and open Feedback first. Your feedback is saved and will send then."
    if (netState === "rlnBlocked")
        return afterRestart
            ? "Messaging starts with RLN on again after a restart: another app starts it before Feedback can. Feedback can send once this Basecamp has an RLN membership. Your feedback is saved."
            : "Another app (for example Chat) started messaging with RLN on, and this Basecamp has no RLN membership, so Feedback can't send. Close that app, quit Basecamp, start it again and open Feedback first. Your feedback is saved and will send then."
    return null
}

// ---- a send delivery refused or gave up on, in plain words (#24) ----
// delivery 0.4 refuses a send it can't take (not started, no peer, RLN rate limit, no membership yet)
// with an error and no event, or accepts it and later reports messageError (e.g. NotPropagated when
// the RLN membership isn't active yet). The feedback stays saved and is retried either way.
function refusalText(err) {
    var e = String(err || "").toLowerCase()
    if (e.indexOf("membership") >= 0 || e.indexOf("rln") >= 0 || e.indexOf("delivery window") >= 0 || e.indexOf("notpropagated") >= 0 || e.indexOf("not propagated") >= 0)
        return "Messaging is still getting this Basecamp ready to send on the testnet (an RLN membership). The first time, that is usually a few minutes, sometimes much longer. Your feedback is saved and will send by itself."
    if (e.indexOf("rate") >= 0 || e.indexOf("quota") >= 0 || e.indexOf("budget") >= 0 || e.indexOf("limit") >= 0)
        return "This Basecamp has reached the testnet's sending limit for now. Your feedback is saved and will send in a few minutes."
    if (e.indexOf("not started") >= 0 || e.indexOf("not connected") >= 0 || e.indexOf("no peer") >= 0 || e.indexOf("context not initialized") >= 0 || e.indexOf("disconnected") >= 0)
        return "Messaging isn't connected to the testnet yet. Your feedback is saved and will send once it is."
    return "Messaging couldn't send it" + (e ? " (" + String(err).slice(0, 120) + ")" : "") + ". Your feedback is saved and will retry."
}
// messageError on 0.4 is (hash, kind, error, ts). "NotStored" = it reached the network but no store
// node confirmed it: the Desk still gets it live, so it counts as sent (a resend would arrive twice).
function errorReachedNetwork(kind) { return String(kind || "") === "NotStored" }

// The status pill: checking until the node is classified, then the honest state (#4).
// -> {text, tone} with tone "neutral" | "success" | "warning" | "error"
function pill(netState, deliveryStatus) {
    if (netState === "wrongNetwork" || netState === "rlnBlocked" || netState === "unreachable") return { text: "Can't send", tone: "error" }
    if (netState !== "ok") return { text: "Checking delivery…", tone: "neutral" }
    var s = String(deliveryStatus || "")
    if (s.indexOf("Connected") >= 0 && s.indexOf("Disconnected") < 0) return { text: "Delivery connected", tone: "success" }
    return { text: "Delivery reconnecting…", tone: "warning" }
}
