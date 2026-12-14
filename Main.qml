// feedback_ui: send feedback on Basecamp. Two forms (quick + questionnaire); each response is
// sealed by feedback_core (crypto_box_seal to the Desk key) and published on the Logos Messaging
// testnet (logos.test, cluster 2) via delivery_module. A send counts only once delivery confirms it,
// a refused send is explained in plain words and retried, and a node another app started on the
// wrong network (or, on delivery 0.3, with RLN on) is detected and explained (net.js). Works with
// delivery_module 0.4 (Testnet v0.4: logos.test preset, RLN on) and 0.3.x (#24). When this Basecamp has
// no messaging membership yet, a NO RLN badge in the header opens a short explanation with a way into
// the RLN Membership app (rln.js).
// Built with the Logos design system; responsive at 390 / 700 / 1280.
import QtQuick 2.15
import QtQuick.Controls
import QtQuick.Layouts 1.15
import QtQuick.LocalStorage 2.15
import Logos.Controls
import Logos.Theme
import "net.js" as Net
import "rln.js" as Rln

Rectangle {
    id: root
    objectName: "feedbackRoot"
    width: 420; height: 760
    color: Theme.palette.background

    // ---- config ----
    readonly property string quickTopic: "/logos-feedback/1/quick/json"
    readonly property string questTopic: "/logos-feedback/1/questionnaire/json"
    readonly property var topics: ["home","app","package-manager","node","wallet","delivery","messaging","onboarding","other"]
    readonly property string appBuild: "0.2.7"
    property int deliveryGen: 4                // 4 = delivery_module >= 0.4, 3 = 0.3.x (net.js, #24)
    property bool genChecked: false            // confirmed from the node's info ids after createNode
    property string lastRefusal: ""            // why delivery refused or failed our last send ("" = none)
    readonly property int confirmTimeoutMs: 60000

    // ---- privacy + anti-scam copy (shared by both forms and the confirmation) ----
    // No environment is auto-attached: we ask the user to include versions when it's a bug (below).
    readonly property string privacyLine: "Your feedback goes to our private Discord channel, visible to the Logos team. If you're reporting a bug, include your OS, Basecamp and app/module versions. Please don't include any personal data. We'll never DM you about your feedback."
    readonly property string shareLabel: "I'm OK if this feedback is discussed in a public channel"
    readonly property string antiScamLine: "We'll never DM you about your feedback."
    property bool publicShare: false            // opt-in flag; a flag for the team only, nothing is sent elsewhere
    property string sentRef: ""                 // the reference code shown after a submit

    // A short, random reference code (FB-XXXX). Random only — never derived from any user, device or
    // node identifier. Lets the team quote it when reposting, so a user recognises their own feedback.
    function genRef() {
        var a = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   // no ambiguous 0/O/1/I
        var s = ""
        for (var i = 0; i < 4; i++) s += a.charAt(Math.floor(Math.random() * a.length))
        return "FB-" + s
    }

    // ---- responsive ----
    readonly property bool compact: width < 600
    readonly property int formW: Math.min(width - 2 * Theme.spacing.xlarge, 560)

    // ---- state ----
    property string connState: "connecting"   // connecting | ready  (gates Send)
    property string deliveryStatus: "starting" // raw delivery_module state for the honest status badge
    property string rlnState: ""               // delivery rlnState name ("" until read)
    // Messaging RLN membership, read-only (rln.js). delivery 0.4 only: rlnState names the registry and
    // rln_module.get_membership_state reads it. Nothing here registers, funds or starts anything; the
    // RLN Membership app explains and guides.
    property var rlnInfo: ({})                 // delivery rlnState's value, as an object
    property string rlnStatus: Rln.UNKNOWN     // active | notActive | unknown | off (rln.js)
    property bool rlnChecking: false           // a read is in flight
    readonly property bool rlnRead: root.deliveryGen === 4 && root.rlnStatus !== Rln.OFF
                                    && typeof logos !== "undefined" && typeof logos.callModuleAsync === "function"
    readonly property bool rlnMissing: root.rlnRead && root.rlnStatus === Rln.NOT_ACTIVE
    readonly property int rlnRefreshMs: 10000
    readonly property int rlnCallTimeoutMs: 95000   // rln_module answers within 90 s (wire-binding.md "Time budgets")
    // the node, as far as we can tell (#4)
    property bool adopted: false               // another app created the node: its config, not ours
    property int cluster: -1                   // from the node's ENR; 2 = logos.test
    property bool unconfirmed: false           // a send on a gated node got no confirmation
    property bool confirmedOnce: false         // delivery confirmed one of our sends on this node
    property string netState: "checking"       // ok | checking | wrongNetwork | rlnBlocked
    property double lastAnswerAt: Date.now()   // last time delivery answered a status call
    readonly property int noAnswerMs: 30000
    property bool _loggedShapes: false         // log the first raw delivery answers once (shapes differ per Basecamp build)
    property string nodePeer: ""               // peer id of a node another app created (new per Basecamp run)
    property bool afterRestart: false          // we advised a restart, and it didn't help (#6)
    // sends waiting for delivery to confirm them (#3): requestId -> {payload, at}
    property var inflight: ({})
    property int inflightCount: 0
    property int unconfirmedCount: 0
    property string lastSend: ""               // sending | sent | saved | unconfirmed
    property int tab: 0                        // 0 quick, 1 questionnaire
    property bool sent: false
    property string note: ""
    property int qRating: 0
    property var pending: []
    property int pendingCount: 0

    function callMod(mod, method, params) {
        var raw = logos.callModule(mod, method, params || [])
        if (!raw || raw === "") return null
        try {
            var v = JSON.parse(raw)
            if (typeof v === "string") v = JSON.parse(v)  // host double-encodes a module's QString return
            return v
        } catch (e) { return { _raw: raw } }
    }

    // ---- deeplink: the home "Share Feedback" tile opens us via the feedback.open
    // intent carrying {topic}; preset the Quick-report dropdown to it. ----
    function presetTopic(t) {
        var i = root.topics.indexOf(t)
        if (i < 0) return
        root.sent = false
        root.tab = 0                 // Quick report
        qTopic.currentIndex = i      // the ComboBox is always instantiated (visible-toggled)
    }
    Connections {
        target: logos
        function onIntentRequested(requestId, intent, params, requesterName) {
            if (intent !== "feedback.open") return
            if (params && params.topic) root.presetTopic(String(params.topic))
            logos.respond(requestId, true, ({}), "")
        }
        // delivery's per-request outcome (#3); data[0] is the requestId send() returned
        function onModuleEventReceived(moduleName, eventName, data) {
            if (moduleName !== "delivery_module") return
            var id = data && data.length > 0 ? String(data[0]) : ""
            if (eventName === "messagePropagated" || eventName === "messageSent") root.confirm(id)
            else if (eventName === "messageError") {
                // 0.4: (hash, kind, error, ts); 0.3: (requestId, hash, error, ts). The error is data[2] in both.
                var kind = data && data.length > 1 ? String(data[1]) : ""
                if (root.deliveryGen === 4 && Net.errorReachedNetwork(kind)) root.confirm(id)
                else root.failed(id, (kind && root.deliveryGen === 4 ? kind + ": " : "") + (data && data.length > 2 ? String(data[2]) : ""))
            }
        }
    }

    // ---- delivery bring-up (adopt-or-create) + what kind of node we got (#4) ----
    function bringUp() {
        var probeRaw = callMod("delivery_module", "getLocalMixPeerRecord", [])
        root.deliveryGen = Net.deliveryGenFromProbe(Net.unwrap(probeRaw))
        console.log("[feedback] delivery generation " + root.deliveryGen + " (probe: " + JSON.stringify(probeRaw) + ")")
        var c = Net.unwrap(callMod("delivery_module", "createNode", [Net.nodeConfig(root.deliveryGen)]))
        if (!c.ok && Net.isAlreadyInitialized(c.error)) root.adopted = true   // someone else's config
        console.log("[feedback] createNode: " + (c.ok ? (root.deliveryGen === 4 ? "created our node (logos.test preset, RLN on)" : "created our node (logos.test spelled out, no RLN gate)")
                                                      : (root.adopted ? "another app owns the node" : "failed: " + c.error)))
        // Start only a node we created. Its owner starts an adopted one; a second start() while the
        // owner's is still running crashes delivery (nim-libp2p quictransport, Basecamp 0.3.2 +
        // delivery 0.3.3, Chat opened 2-4 s before Feedback), taking messaging down for every app.
        if (!root.adopted) callMod("delivery_module", "start", [])
    }
    function reclassify() {
        var before = root.netState
        root.netState = Net.classify({ gen: root.deliveryGen, adopted: root.adopted, cluster: root.cluster, rln: root.rlnState,
                                       noAnswer: Date.now() - root.lastAnswerAt > root.noAnswerMs,
                                       unconfirmed: root.unconfirmed, confirmed: root.confirmedOnce })
        root.updateAdvice()
        if (root.netState !== before)
            console.log("[feedback] delivery: " + root.netState + " (adopted=" + root.adopted + ", cluster=" + root.cluster
                        + ", rln=" + (root.rlnState || "?") + ", status=" + root.deliveryStatus + (root.afterRestart ? ", after restart" : "") + ")")
    }
    // Remember the node we told the user to restart away from; seeing a different one still blocked
    // means the restart didn't help, so stop advising it (#6).
    function updateAdvice() {
        var blocked = root.netState === "wrongNetwork" || root.netState === "rlnBlocked"   // not "unreachable": a restart is the fix there
        if (!blocked) {
            if (root.netState === "ok") root._kvSet("adviceNode", "")
            root.afterRestart = false
            return
        }
        if (!root.nodePeer) return
        var advised = root._kvGet("adviceNode")
        if (Net.isLoop(advised, root.nodePeer)) root.afterRestart = true
        else if (!advised) root._kvSet("adviceNode", root.nodePeer)
    }
    Timer {
        interval: 1500; running: true; repeat: true
        onTriggered: {
            var csRaw = callMod("delivery_module", "getConnectionStatus", [])
            var rsRaw = callMod("delivery_module", "rlnState", [])
            if (!root._loggedShapes && csRaw) {
                root._loggedShapes = true
                console.log("[feedback] delivery answers: getConnectionStatus=" + JSON.stringify(csRaw) + " rlnState=" + JSON.stringify(rsRaw))
            }
            var cs = Net.unwrap(csRaw)
            if (cs.ok && cs.value) { root.deliveryStatus = String(cs.value); root.lastAnswerAt = Date.now() }
            root.rlnState = Net.rlnStateName(Net.unwrap(rsRaw).value)
            root.rlnInfo = Rln.stateObject(Net.unwrap(rsRaw).value)
            if (root.deliveryStatus.indexOf("Connected") >= 0 && root.deliveryStatus.indexOf("Disconnected") < 0) root.connState = "ready"
            if (!root.genChecked && root.connState === "ready") {
                root.genChecked = true   // the node's own answer wins over the pre-createNode probe
                var g = Net.deliveryGenFromInfoIds(Net.unwrap(callMod("delivery_module", "getAvailableNodeInfoIDs", [])).value)
                if (g && g !== root.deliveryGen) { console.log("[feedback] delivery generation is " + g + " (node info ids)"); root.deliveryGen = g }
            }
            if (root.cluster < 0 && root.connState === "ready")
                root.cluster = Net.clusterFromEnr(Net.unwrap(callMod("delivery_module", "getNodeInfo", [Net.enrInfoId(root.deliveryGen)])).value)
            if (root.adopted && !root.nodePeer && root.connState === "ready")
                root.nodePeer = String(Net.unwrap(callMod("delivery_module", "getNodeInfo", [Net.peerInfoId(root.deliveryGen)])).value || "")
            root.reclassify()
        }
    }
    Component.onCompleted: {
        if (typeof logos !== "undefined" && logos.onModuleEvent) {
            logos.onModuleEvent("delivery_module", "messagePropagated")
            logos.onModuleEvent("delivery_module", "messageSent")
            logos.onModuleEvent("delivery_module", "messageError")
        }
        bringUp(); loadQueue()
    }

    // ---- RLN membership (read-only) ----
    // Async (callModuleAsync): get_membership_state may take up to 90 s and must not block the view.
    // Only on delivery 0.4 with a node (connState ready, a node Feedback created or adopted), so
    // reading never brings up messaging or loads rln_module by itself; delivery 0.4 depends on it.
    function readRln() {
        if (root.rlnChecking || !root.rlnRead || root.connState !== "ready") return
        var before = Rln.statusBeforeQuery(root.rlnInfo, true)
        if (before !== null) { root.publishRln(before); return }
        root.rlnChecking = true
        var sc = Rln.scope(root.rlnInfo)
        logos.callModuleAsync("rln_module", "get_membership_state", [sc.registryId, sc.rlnIdentifier], function (payload) {
            var a = Rln.membershipAnswer(payload)
            root.rlnChecking = false
            root.publishRln(a.error ? Rln.UNKNOWN : Rln.statusFromMembership(a.answer))
        }, root.rlnCallTimeoutMs)
    }
    function publishRln(status) {
        if (status !== root.rlnStatus) console.log("[feedback] rln: messaging membership " + status)
        root.rlnStatus = status
        if (root.lastSend === "saved") root.note = root.savedNote()   // Send says what the line says
    }
    // basecamp.apps.launch opens the RLN Membership app, or has the shell offer to install it. The
    // answer is always "ok" by design (no installed-app oracle), so there is nothing to wait for.
    function openRlnApp() {
        if (typeof logos !== "undefined" && typeof logos.request === "function")
            // Declared under `uses` in metadata.json: Basecamp refuses an undeclared intent
            // (not_declared) and the button then does nothing.
            logos.request("basecamp.apps.launch", { app: "rln_ui" }, function (res) {
                console.log("[feedback] basecamp.apps.launch rln_ui:", JSON.stringify(res))
            })
    }
    Timer {
        interval: root.rlnRefreshMs; repeat: true; triggeredOnStart: true
        running: root.rlnRead && root.connState === "ready"
        onTriggered: root.readRln()
    }

    // ---- degraded-mode queue (local, persisted) + auto-retry ----
    function _db() {
        try { return LocalStorage.openDatabaseSync("feedback_ui_queue", "1.0", "feedback drafts", 200000) }
        catch (e) { return null }
    }
    function loadQueue() {
        var db = _db(); if (!db) return
        try { db.transaction(function(tx) {
            tx.executeSql("CREATE TABLE IF NOT EXISTS q(payload TEXT)")
            var rs = tx.executeSql("SELECT payload FROM q"); var arr = []
            for (var i = 0; i < rs.rows.length; i++) { try { arr.push(JSON.parse(rs.rows.item(i).payload)) } catch (e) {} }
            root.pending = arr; root.pendingCount = arr.length
        }) } catch (e) {}
    }
    function _kvGet(k) {
        var db = _db(); if (!db) return ""
        var v = ""
        try { db.transaction(function(tx) {
            tx.executeSql("CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v TEXT)")
            var rs = tx.executeSql("SELECT v FROM kv WHERE k = ?", [k])
            if (rs.rows.length > 0) v = rs.rows.item(0).v || ""
        }) } catch (e) {}
        return v
    }
    function _kvSet(k, v) {
        var db = _db(); if (!db) return
        try { db.transaction(function(tx) {
            tx.executeSql("CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v TEXT)")
            tx.executeSql("INSERT OR REPLACE INTO kv(k, v) VALUES(?, ?)", [k, v])
        }) } catch (e) {}
    }
    function saveQueue() {
        var db = _db(); if (!db) return
        try { db.transaction(function(tx) {
            tx.executeSql("CREATE TABLE IF NOT EXISTS q(payload TEXT)"); tx.executeSql("DELETE FROM q")
            for (var i = 0; i < root.pending.length; i++) tx.executeSql("INSERT INTO q VALUES(?)", [JSON.stringify(root.pending[i])])
        }) } catch (e) {}
    }
    // Send one response. Returns delivery's requestId, or "" when it can't go now (then it stays queued).
    function trySend(payload) {
        if (root.connState !== "ready" || !Net.canSend(root.netState)) return ""
        var sealed = callMod("feedback_core", "seal", [JSON.stringify(payload)])
        if (!sealed || !sealed.ok) return ""
        var topic = payload.kind === "questionnaire" ? root.questTopic : root.quickTopic
        var r = Net.unwrap(callMod("delivery_module", "send", [topic, sealed.ciphertext_b64]))
        if (!r.ok || !r.value) {
            // 0.4 refuses outright (no event) when it can't take the message: keep it queued, say why
            var why = r.error || "no answer from messaging"
            if (why !== root.lastRefusal) console.log("[feedback] send refused: " + why)
            root.lastRefusal = why
            return ""
        }
        root.lastRefusal = ""
        var id = String(r.value), m = root.inflight
        m[id] = { payload: payload, at: Date.now() }
        root.inflight = m; root.inflightCount = Object.keys(m).length
        return id
    }
    function enqueue(payload) {
        root.pending.push(payload); root.pendingCount = root.pending.length; root.saveQueue()
    }
    // Why a saved response hasn't gone: the node's network first, then RLN when it explains the wait
    // (the same state the RLN line shows), then delivery's own refusal.
    function savedNote() {
        return Net.bannerText(root.netState, root.afterRestart)
            || (root.rlnRead ? Rln.waitNote(root.rlnStatus) : null)
            || (root.lastRefusal ? Net.refusalText(root.lastRefusal) : ("Saved. It will send when messaging is ready (" + root.pendingCount + " queued)."))
    }
    function submit(payload) {
        payload.v = 1; payload.ts = Date.now()
        payload.build = root.appBuild            // the feedback app's own version (no environment auto-attached)
        payload.public_share = root.publicShare  // opt-in team flag (#2)
        payload.ref = root.genRef()              // reference code (#4)
        root.sentRef = payload.ref
        root.sent = true
        if (root.trySend(payload)) { root.lastSend = "sending"; root.note = "" }
        else { root.enqueue(payload); root.lastSend = "saved"; root.note = root.savedNote() }
    }
    // delivery confirmed it: the message left this node
    function confirm(id) {
        var m = root.inflight
        if (!(id in m)) return
        delete m[id]; root.inflight = m; root.inflightCount = Object.keys(m).length
        root.confirmedOnce = true; root.unconfirmed = false; root.reclassify()
        if (root.lastSend === "sending" || root.lastSend === "unconfirmed") root.lastSend = "sent"
    }
    // delivery gave up on it: back to the queue, with the reason
    function failed(id, reason) {
        var m = root.inflight
        if (!(id in m)) return
        var p = m[id].payload
        delete m[id]; root.inflight = m; root.inflightCount = Object.keys(m).length
        root.enqueue(p)
        console.log("[feedback] send failed: " + (reason || "delivery error"))
        root.lastRefusal = reason || "delivery error"
        if (root.lastSend === "sending" || root.lastSend === "saved") { root.lastSend = "saved"; root.note = root.savedNote() }
    }
    // No confirmation in time. On a node another app started with RLN on, the gate deferred it: it
    // never left, so queue it again. Otherwise it may still arrive; never resend it (the Desk would get
    // it twice), just say it isn't confirmed.
    function checkInflight() {
        var m = root.inflight, now = Date.now(), changed = false
        for (var id in m) {
            if (now - m[id].at < root.confirmTimeoutMs) continue
            var p = m[id].payload
            delete m[id]; changed = true
            if (root.deliveryGen !== 4 && root.adopted && Net.rlnGated(root.rlnState)) { root.enqueue(p); root.unconfirmed = true }
            else root.unconfirmedCount++
        }
        if (!changed) return
        root.inflight = m; root.inflightCount = Object.keys(m).length; root.reclassify()
        if (root.lastSend === "sending") {
            if (root.unconfirmed) { root.lastSend = "saved"; root.note = root.savedNote() }
            else root.lastSend = "unconfirmed"
        }
    }
    function flushQueue() {
        if (root.pending.length === 0 || root.connState !== "ready" || !Net.canSend(root.netState)) return
        var still = []
        for (var i = 0; i < root.pending.length; i++) if (!root.trySend(root.pending[i])) still.push(root.pending[i])
        if (still.length !== root.pending.length) {
            root.pending = still; root.pendingCount = still.length; root.saveQueue()
            // a saved response went out on a retry: the confirmation follows it again (#24)
            if (root.lastSend === "saved") { root.lastSend = "sending"; root.note = "" }
        } else if (root.lastSend === "saved" && root.lastRefusal) root.note = root.savedNote()   // the latest reason
    }
    Timer { interval: 4000; running: true; repeat: true; onTriggered: { root.checkInflight(); root.flushQueue() } }

    // ---- UI ----
    LogosScrollView {
        anchors.fill: parent
        contentWidth: availableWidth

        ColumnLayout {
            width: root.formW
            x: Math.max(Theme.spacing.xlarge, (root.width - width) / 2)
            y: Theme.spacing.xlarge
            spacing: Theme.spacing.large

            // ── Header: title + description + status badges (receiver-style). On a narrow window the
            // badges go under the title, so the row never pushes the page past the window edge.
            GridLayout {
                id: header
                readonly property bool narrow: root.formW < 480
                Layout.fillWidth: true
                columns: narrow ? 1 : 2
                columnSpacing: Theme.spacing.small
                rowSpacing: Theme.spacing.small
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    LogosText {
                        text: "Feedback"
                        font.pixelSize: Theme.typography.panelTitleText
                        font.weight: Theme.typography.weightBold
                    }
                    LogosText {
                        text: "Share your feedback with the Basecamp team"
                        color: Theme.palette.textSecondary
                        font.pixelSize: Theme.typography.secondaryText
                        wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                }
                RowLayout {
                Layout.alignment: header.narrow ? Qt.AlignLeft : Qt.AlignRight | Qt.AlignVCenter
                spacing: Theme.spacing.small
                // Read and not active only (never for unknown, unreadable or RLN off). The LEZ app's
                // status chip pattern: tap for help, a tooltip on hover; the hit area is 44 px.
                Item {
                    id: rlnChip
                    objectName: "rlnBadgeTap"
                    Layout.alignment: Qt.AlignVCenter
                    visible: root.rlnMissing
                    // 44 px touch target (the runtime design system has no Theme token for it).
                    implicitWidth: Math.max(rlnBadge.width, 44)
                    implicitHeight: 44
                    LogosBadge {
                        id: rlnBadge
                        objectName: "rlnBadge"
                        anchors.centerIn: parent
                        text: qsTr("No RLN")
                        color: Theme.palette.error
                    }
                    HoverHandler { id: rlnChipHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: rlnDialog.open() }
                    ToolTip.visible: rlnChipHover.hovered
                    ToolTip.delay: 400
                    ToolTip.text: qsTr("This Basecamp has no messaging membership, so feedback can't be sent yet. Click for help.")
                }
                LogosBadge {
                    objectName: "deliveryPill"
                    Layout.alignment: Qt.AlignVCenter
                    readonly property var p: Net.pill(root.netState, root.deliveryStatus)
                    text: p.text
                    color: p.tone === "success" ? Theme.palette.success
                         : p.tone === "warning" ? Theme.palette.warning
                         : p.tone === "error"   ? Theme.palette.error
                         :                        Theme.palette.textSecondary
                }
                }
            }

            // the node can't carry our feedback: say why and what to do (#4)
            Rectangle {
                Layout.fillWidth: true; radius: Theme.spacing.radiusSmall
                color: Theme.palette.surface; border.color: Theme.palette.error; border.width: 1
                Layout.preferredHeight: netT.implicitHeight + 2 * Theme.spacing.small
                visible: Net.bannerText(root.netState, root.afterRestart) !== null
                LogosText {
                    id: netT; objectName: "netBanner"
                    anchors.fill: parent; anchors.margins: Theme.spacing.small
                    wrapMode: Text.WordWrap; color: Theme.palette.error; font.pixelSize: 12
                    text: Net.bannerText(root.netState, root.afterRestart) || ""
                }
            }

            // degraded banner
            Rectangle {
                Layout.fillWidth: true; radius: Theme.spacing.radiusSmall
                color: Theme.palette.surface; border.color: Theme.palette.primary; border.width: 1
                Layout.preferredHeight: bannerT.implicitHeight + 2 * Theme.spacing.small
                visible: root.pendingCount > 0 || root.unconfirmedCount > 0
                LogosText {
                    id: bannerT; anchors.fill: parent; anchors.margins: Theme.spacing.small
                    wrapMode: Text.WordWrap; color: Theme.palette.primary; font.pixelSize: 12
                    text: "⏳ " + root.pendingCount + " saved, not sent yet." + (root.unconfirmedCount > 0 ? " " + root.unconfirmedCount + " sent but not confirmed." : "")
                }
            }

            // tabs — LogosTabBar owns the sliding indicator
            LogosTabBar {
                id: tabBar
                Layout.fillWidth: true; visible: !root.sent
                currentIndex: root.tab
                onCurrentIndexChanged: root.tab = currentIndex
                LogosTabButton { text: "Quick report" }
                LogosTabButton { text: "Questionnaire" }
            }

            // ---- Quick form ----
            ColumnLayout {
                Layout.fillWidth: true; spacing: Theme.spacing.medium
                visible: !root.sent && root.tab === 0
                LogosTextField { id: qTitle; Layout.fillWidth: true; placeholderText: "Title"
                    onTextChanged: if (text.length > 120) text = text.slice(0, 120) }
                LogosComboBox { id: qTopic; Layout.fillWidth: true; model: root.topics }
                LogosTextArea { id: qMsg; Layout.fillWidth: true; Layout.minimumHeight: 128
                    placeholderText: "What happened? What would you change?"
                    wrapMode: TextArea.Wrap
                    onTextChanged: if (text.length > 2000) text = text.slice(0, 2000) }
                LogosText { text: qMsg.text.length + " / 2000"; color: Theme.palette.textTertiary; font.pixelSize: 11; Layout.alignment: Qt.AlignRight }
                SubmitExtras {}
                LogosButton {
                    Layout.fillWidth: true; variant: LogosButton.Variant.Primary
                    text: "Send"
                    enabled: root.connState !== "connecting" && (qTitle.text.length > 0 || qMsg.text.length > 0)
                    onClicked: root.submit({ kind:"quick", title:qTitle.text, topic:root.topics[qTopic.currentIndex], message:qMsg.text })
                }
            }

            // ---- Questionnaire ----
            ColumnLayout {
                Layout.fillWidth: true; spacing: Theme.spacing.large
                visible: !root.sent && root.tab === 1
                LogosText { text: "1. Rate Basecamp so far (1 poor – 5 great)"; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                RowLayout {
                    spacing: Theme.spacing.small
                    Repeater {
                        model: 5
                        LogosButton {
                            text: (index + 1); Layout.fillWidth: true
                            variant: root.qRating === index + 1 ? LogosButton.Variant.Primary : LogosButton.Variant.Secondary
                            onClicked: root.qRating = index + 1
                        }
                    }
                }
                QQ { id: a2; prompt: "2. What has Basecamp been useful for?" }
                QQ { id: a3; prompt: "3. Which modules/apps are you most excited about?" }
                QQ { id: a4; prompt: "4. One thing you'd improve right now?" }
                SubmitExtras {}
                LogosButton {
                    Layout.fillWidth: true; variant: LogosButton.Variant.Primary
                    text: "Submit"
                    enabled: root.connState !== "connecting" && root.qRating > 0
                    onClicked: root.submit({ kind:"questionnaire", answers:{ q1:root.qRating, q2:a2.answer, q3:a3.answer, q4:a4.answer } })
                }
            }

            // ---- confirmation ----
            ColumnLayout {
                Layout.fillWidth: true; spacing: Theme.spacing.medium; visible: root.sent
                LogosText {
                    objectName: "sendState"
                    font.pixelSize: 18; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    text: root.lastSend === "sent"        ? "Thanks, your feedback was sent."
                        : root.lastSend === "sending"     ? "Sending your feedback…"
                        : root.lastSend === "unconfirmed" ? "Sent, but not confirmed yet."
                        :                                   "Saved. Not sent yet."
                }
                LogosText { text: root.note; color: Theme.palette.textTertiary; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true; visible: root.note.length > 0 }
                // reference code (#4): quote it if the team reposts your feedback publicly
                Rectangle {
                    Layout.fillWidth: true; radius: Theme.spacing.radiusSmall
                    color: Theme.palette.surface; border.color: Theme.palette.border; border.width: 1
                    Layout.preferredHeight: refCol.implicitHeight + 2 * Theme.spacing.small
                    visible: root.sentRef.length > 0
                    ColumnLayout {
                        id: refCol
                        anchors.fill: parent; anchors.margins: Theme.spacing.small; spacing: 2
                        LogosText { text: "Your reference"; color: Theme.palette.textTertiary; font.pixelSize: 11; Layout.fillWidth: true }
                        LogosText { objectName: "refCode"; text: root.sentRef; font.pixelSize: 18; font.weight: Theme.typography.weightBold; Layout.fillWidth: true }
                    }
                }
                // anti-scam note (#3): also covers the reference code
                LogosText {
                    objectName: "antiScamConfirm"
                    text: root.antiScamLine + " We'll never ask you for your reference code."
                    color: Theme.palette.warning; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true
                }
                LogosButton { text: "Send another"; variant: LogosButton.Variant.Secondary
                    onClicked: { qTitle.text=""; qMsg.text=""; root.qRating=0; a2.answer=""; a3.answer=""; a4.answer=""; root.note=""; root.lastSend=""; root.sentRef=""; root.publicShare=false; root.sent=false } }
            }
        }
    }

    component QQ: ColumnLayout {
        id: qq
        property alias answer: ta.text
        property string prompt
        Layout.fillWidth: true; spacing: Theme.spacing.tiny
        LogosText { text: qq.prompt; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        LogosTextArea { id: ta; Layout.fillWidth: true; Layout.minimumHeight: 76; wrapMode: TextArea.Wrap
            onTextChanged: if (text.length > 1000) text = text.slice(0, 1000) }
    }

    // Shared tail for both forms (#2, #3, #5): what gets auto-attached, the privacy note + opt-in
    // sharing flag, and the anti-scam note by the submit button. One source of truth (root.publicShare).
    component SubmitExtras: ColumnLayout {
        Layout.fillWidth: true; spacing: Theme.spacing.small
        LogosText { text: root.privacyLine; color: Theme.palette.textSecondary; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        LogosCheckbox {
            objectName: "shareCheckbox"
            Layout.fillWidth: true
            checked: root.publicShare
            onToggled: root.publicShare = checked
            // override the default single-line label so the long text wraps at phone width
            contentItem: LogosText {
                text: root.shareLabel
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.typography.primaryText
                color: Theme.palette.text
                verticalAlignment: Text.AlignVCenter
                leftPadding: 24 + Theme.spacing.small   // room for the 24px indicator + spacing
            }
        }
    }

    // What "No RLN" means, in the LEZ app's NodeOfflineDialog shape. Why there's no membership and
    // what to do is the RLN Membership app's job: the main action opens it (or the shell offers to
    // install it). Opened from the header chip only; never on its own.
    LogosDialog {
        id: rlnDialog
        objectName: "rlnDialog"

        // Text never wider than 400, nor than the app leaves on a phone.
        readonly property bool compact: parent ? parent.width < 480 : false
        readonly property real maxTextWidth: Math.min(400, (parent ? parent.width : 440) - 4 * Theme.spacing.large)

        parent: root
        modal: true
        dim: true
        padding: Theme.spacing.large
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        anchors.centerIn: parent

        contentItem: ColumnLayout {
            objectName: "rlnDialogBody"
            spacing: Theme.spacing.large

            LogosText {
                objectName: "rlnDialogTitle"
                Layout.fillWidth: true
                Layout.maximumWidth: rlnDialog.maxTextWidth
                wrapMode: Text.WordWrap
                text: qsTr("No messaging membership")
                font.pixelSize: Theme.typography.titleText
                font.weight: Theme.typography.weightBold
                color: Theme.palette.text
            }
            LogosText {
                Layout.fillWidth: true
                Layout.maximumWidth: rlnDialog.maxTextWidth
                wrapMode: Text.WordWrap
                color: Theme.palette.textSecondary
                text: qsTr("Feedback goes out over Logos Messaging, and sending there needs an RLN membership. "
                           + "This Basecamp doesn't have one yet, so your feedback waits here and sends by itself "
                           + "once it does. The RLN Membership app shows why and what to do.")
            }
            LogosText {
                Layout.fillWidth: true
                Layout.maximumWidth: rlnDialog.maxTextWidth
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.typography.secondaryText
                color: Theme.palette.textSubtle
                text: qsTr("Nothing is lost: what you write is saved and sends by itself.")
            }
            LogosText {
                Layout.fillWidth: true
                Layout.maximumWidth: rlnDialog.maxTextWidth
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.typography.secondaryText
                color: Theme.palette.textSubtle
                text: qsTr("Not installed? Basecamp offers to install it from the apps catalog at apps.alisher.xyz.")
            }
            // Side by side, right-aligned; on a phone stacked full width, the main action last.
            GridLayout {
                Layout.topMargin: Theme.spacing.medium
                Layout.fillWidth: true
                Layout.maximumWidth: rlnDialog.compact ? rlnDialog.maxTextWidth : Number.POSITIVE_INFINITY
                columns: rlnDialog.compact ? 1 : 3
                columnSpacing: Theme.spacing.medium
                rowSpacing: Theme.spacing.small
                Item { Layout.fillWidth: true; visible: !rlnDialog.compact }
                LogosButton {
                    objectName: "rlnDialogNotNow"
                    Layout.fillWidth: rlnDialog.compact
                    text: qsTr("Not now")
                    onClicked: rlnDialog.close()
                }
                LogosButton {
                    objectName: "rlnOpenApp"
                    Layout.fillWidth: rlnDialog.compact
                    text: qsTr("Open RLN Membership")
                    variant: LogosButton.Variant.Primary
                    onClicked: {
                        root.openRlnApp()
                        rlnDialog.close()
                    }
                }
            }
        }
    }
}
