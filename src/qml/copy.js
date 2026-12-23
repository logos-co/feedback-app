.pragma library
// What feedback_ui says, from the state feedback_core reports (no decisions in here: feedback_core
// makes them, see its status() contract). Display wording only, no Qt APIs, tested in
// tests/copy.test.mjs. Moved from net.js / rln.js (feedback_ui <= 0.2.7), wording unchanged.

// The header pill. network: feedback_core's status().network; connection: status().connection;
// reachable: feedback_core answered. -> {text, tone} with tone neutral | success | warning | error
function pill(network, connection, reachable) {
    if (!reachable) return { text: "Checking delivery…", tone: "neutral" }
    if (network === "wrongNetwork" || network === "unreachable") return { text: "Can't send", tone: "error" }
    if (network !== "ok") return { text: "Checking delivery…", tone: "neutral" }
    if (connection === "connected") return { text: "Delivery connected", tone: "success" }
    return { text: "Delivery reconnecting…", tone: "warning" }
}

// The banner when the node can't carry feedback (null = nothing to say). afterRestart: restarting
// already didn't help (#6).
function bannerText(network, afterRestart) {
    if (network === "wrongNetwork")
        return afterRestart
            ? "Messaging is on a different network again after a restart: another app starts it before Feedback can. Feedback can't send from this Basecamp for now. Your feedback is saved."
            : "Another app (for example Chat) started messaging on a different network, so Feedback can't reach the testnet. Close that app, quit Basecamp, start it again and open Feedback first. Your feedback is saved and will send then."
    if (network === "unreachable")
        return "Messaging isn't answering. If another app (for example Chat) started it, it may have stopped. Close that app, quit Basecamp, start it again and open Feedback first. Your feedback is saved and will send then."
    return null
}

// A send delivery refused or gave up on. kind: status().refusal.kind; detail: its words.
function refusalText(kind, detail) {
    if (kind === "rln")
        return "Messaging is still getting this Basecamp ready to send on the testnet (an RLN membership). The first time, that is usually a few minutes, sometimes much longer. Your feedback is saved and will send by itself."
    if (kind === "rate")
        return "This Basecamp has reached the testnet's sending limit for now. Your feedback is saved and will send in a few minutes."
    if (kind === "notConnected")
        return "Messaging isn't connected to the testnet yet. Your feedback is saved and will send once it is."
    var d = String(detail || "")
    return "Messaging couldn't send it" + (d ? " (" + d.slice(0, 120) + ")" : "") + ". Your feedback is saved and will retry."
}

// While there is no messaging membership; null when RLN doesn't explain the wait.
function waitNote(rln) {
    return rln === "notActive" ? "Saved. It sends by itself once this Basecamp has a messaging membership." : null
}

// Why a saved response hasn't gone: the node's network first, then RLN, then delivery's refusal.
// status: feedback_core's status() (may be {}).
function savedNote(status) {
    var s = status || {}
    var r = s.refusal || null
    return bannerText(s.network, !!s.after_restart)
        || waitNote(s.rln)
        || (r ? refusalText(r.kind, r.detail) : "Saved. It will send when messaging is ready (" + (s.queued || 0) + " queued).")
}

// feedback_core didn't take the response (its error code), in plain words.
function refusedText(code) {
    var c = String(code || "")
    if (c === "unreachable")
        return "Feedback's core module didn't answer, so nothing was sent. Try again in a moment."
    if (c === "empty")
        return "Write a title or a message first. Nothing was sent."
    if (c === "bad_rating")
        return "Pick a rating from 1 to 5 first. Nothing was sent."
    if (c.indexOf("too_long:") === 0 || c === "too_large")
        return "This feedback is too long to send. Shorten it and try again. Nothing was sent."
    return "Feedback couldn't take this response (" + c + "). Nothing was sent."
}

// The confirmation line for the response on screen (backend sendState).
function sendStateText(state) {
    if (state === "sent") return "Thanks, your feedback was sent."
    if (state === "sending" || state === "submitting" || state === "") return "Sending your feedback…"
    if (state === "unconfirmed") return "Sent, but not confirmed yet."
    if (state === "refused") return "Not sent."
    return "Saved. Not sent yet."
}
