// QML test for the Feedback view (src/qml/Main.qml) against a stand-in backend: what the screen
// shows for the state feedback_ui_backend reports. Run: tests/run.sh (qmltestrunner, offscreen).
import QtQuick
import QtTest
import "../../src/qml"

Item {
    id: top
    width: 420; height: 760

    // Basecamp's `logos` object, as much of it as the view uses. Main.qml finds it by name.
    QtObject {
        id: logos
        signal viewModuleReadyChanged(string moduleName, bool isReady)
        signal intentRequested(string requestId, string intent, var params, string requesterName)
        function module(name) { return name === "feedback_ui" ? backend : null }
        function isViewModuleReady(name) { return name === "feedback_ui" }
        function respond(requestId, ok, result, error) {}
        function request(intent, params, cb) {}
    }

    // feedback_ui_backend's interface (src/feedback_ui.rep).
    QtObject {
        id: backend
        property var status: ({})
        property bool coreReachable: true
        property string sendState: ""
        property string sentRef: ""
        property string refusedCode: ""
        function submit(form) { sendState = "sending"; sentRef = "FB-T3ST" }
        function clearResponse() { sendState = ""; sentRef = "" }
    }

    readonly property var upReconnecting: ({ network: "ok", connection: "disconnected", node_ready: true, can_send: true,
                                             rln: "active", queued: 0, sending: 0, unconfirmed: 0,
                                             node: { state: "up", try: 1, tries: 5 } })

    Main { id: view; anchors.fill: parent }

    TestCase {
        name: "FeedbackView"
        when: windowShown

        function item(name) {
            const o = findChild(view, name)
            verify(o !== null, "no " + name)
            return o
        }
        function init() {
            backend.clearResponse()
            view.backToForm()
            backend.status = top.upReconnecting
        }

        function test_compose_keeps_the_connection_badge() {
            verify(item("deliveryPill").visible)
            compare(item("deliveryPill").text, "Delivery reconnecting…")
            verify(item("quickSend").visible)
        }

        function test_sent_screen_drops_the_badge_and_says_delivered() {
            view.submit({ kind: "quick", title: "[test] sent screen", topic: "home", message: "m" })
            backend.sendState = "sent"
            compare(item("sendState").text, "Thanks, your feedback was sent.")
            compare(item("refCode").text, "FB-T3ST")
            verify(!item("deliveryPill").visible, "connection badge on the sent screen")
            verify(item("deliveredLine").visible)
            compare(item("deliveredLine").text, "Delivered. The messaging network confirmed it.")
        }

        // While feedback_core has not answered the submit yet, the screen offers no way back: a
        // "Send another" then would clear the response and let the late answer fill it again.
        function test_no_way_back_until_feedback_core_answers() {
            view.submit({ kind: "quick", title: "[test] submitting", topic: "home", message: "m" })
            backend.sendState = "submitting"
            verify(!item("sendAnother").visible, "Send another while the submit is unanswered")
            verify(!item("backToForm").visible)
            backend.sendState = "sending"
            verify(item("sendAnother").visible)
        }

        function test_no_delivered_line_before_delivery_confirms() {
            view.submit({ kind: "quick", title: "[test] sending", topic: "home", message: "m" })
            verify(!item("deliveredLine").visible)
            backend.sendState = "unconfirmed"
            verify(!item("deliveredLine").visible)
        }

        function test_compose_shows_each_node_try_then_the_failure() {
            backend.status = { network: "checking", connection: "unknown", can_send: false, rln: "unknown",
                               queued: 0, sending: 0, unconfirmed: 0,
                               node: { state: "retrying", try: 2, tries: 5, error: "token not recognized" } }
            compare(item("deliveryPill").text, "Connecting (try 2 of 5)")
            verify(item("nodeNote").visible)
            compare(item("nodeNote").text, "Connecting to the delivery network (try 2 of 5).")
            backend.status = { network: "checking", connection: "unknown", can_send: false, rln: "unknown",
                               queued: 0, sending: 0, unconfirmed: 0,
                               node: { state: "failed", try: 5, tries: 5, error: "token not recognized" } }
            compare(item("deliveryPill").text, "Can't send")
            verify(!item("nodeNote").visible)
            verify(item("netBanner").visible)
            verify(item("netBanner").text.indexOf("didn't start after 5 tries") >= 0, item("netBanner").text)
        }
    }
}
