// feedback_ui: send feedback on Basecamp. Two forms (quick + questionnaire). The view renders
// state and sends user actions; it calls no module (G4). Its backend (feedback_ui_backend,
// src/FeedbackUiBackend.*) mirrors feedback_core, which owns everything behind the screen: the
// delivery node, sealing each response to the Feedback Desk, sending it, confirming it, the queue,
// and reading the RLN membership. Nothing shows "sent" before delivery
// confirms it; a state feedback_core can't report shows as "Checking" (G2, G8). Wording: copy.js.
// Built with the Logos design system; responsive at 390 / 700 / 1280.

import QtQuick 2.15
import QtQuick.Controls
import QtQuick.Layouts 1.15
import Logos.Controls
import Logos.Theme
import "copy.js" as Copy

Rectangle {
    id: root
    objectName: "feedbackRoot"
    width: 420; height: 760
    color: Theme.palette.background

    readonly property var backend: logos.module("feedback_ui")
    // `ready` follows viewModuleReadyChanged: isViewModuleReady() is a method, a binding on it never refreshes.
    property bool ready: false
    Connections {
        target: logos
        function onViewModuleReadyChanged(moduleName, isReady) {
            if (moduleName === "feedback_ui")
                root.ready = isReady && root.backend !== null
        }
        // The home "Share Feedback" tile (and other apps) open us via feedback.open carrying
        // {topic}: preset the Quick-report dropdown. A topic we don't list is ignored (G1).
        function onIntentRequested(requestId, intent, params, requesterName) {
            if (intent !== "feedback.open") return
            if (params && params.topic) root.presetTopic(String(params.topic))
            logos.respond(requestId, true, ({}), "")
        }
    }
    Component.onCompleted: root.ready = root.backend !== null && logos.isViewModuleReady("feedback_ui")

    // ---- data in (from the backend) ----
    readonly property var status: root.ready && root.backend.status ? root.backend.status : ({})
    readonly property bool coreReachable: root.ready && root.backend.coreReachable
    readonly property string sendState: root.ready ? root.backend.sendState : ""
    readonly property string sentRef: root.ready ? root.backend.sentRef : ""
    readonly property string refusedCode: root.ready ? root.backend.refusedCode : ""
    // Send opens once feedback_core answers. It takes the response whatever the node's state: it
    // sends when it can and otherwise keeps it queued, and the confirmation says which.
    readonly property bool canSubmit: root.coreReachable
    readonly property bool rlnMissing: root.coreReachable && root.status.rln === "notActive"
    readonly property int queuedCount: root.status.queued || 0
    readonly property int unconfirmedCount: root.status.unconfirmed || 0
    readonly property string banner: root.coreReachable ? (Copy.bannerText(root.status.network, root.status.after_restart === true, root.status.node) || "") : ""
    readonly property string nodeNote: root.coreReachable ? (Copy.nodeNote(root.status.node) || "") : ""

    // ---- config + copy ----
    readonly property var topics: ["home","app","package-manager","node","wallet","delivery","messaging","onboarding","other"]
    readonly property string appBuild: "0.3.0"
    // No environment is auto-attached: we ask the user to include versions when it's a bug (below).
    readonly property string privacyLine: "Your feedback goes to our private Discord channel, visible to the Logos team. If you're reporting a bug, include your OS, Basecamp and app/module versions. Please don't include any personal data. We'll never DM you about your feedback."
    readonly property string shareLabel: "I'm OK if this feedback is discussed in a public channel"
    readonly property string antiScamLine: "We'll never DM you about your feedback."

    // ---- view state ----
    property int tab: 0                        // 0 quick, 1 questionnaire
    property bool sent: false                  // the confirmation pane is up
    property int qRating: 0
    property bool publicShare: false           // opt-in flag; a flag for the team only, nothing is sent elsewhere

    // ---- responsive ----
    readonly property bool compact: width < 600
    readonly property int formW: Math.min(width - 2 * Theme.spacing.xlarge, 560)

    // ---- user actions ----
    function presetTopic(t) {
        var i = root.topics.indexOf(t)
        if (i < 0) return
        root.sent = false
        root.tab = 0                 // Quick report
        qTopic.currentIndex = i      // the ComboBox is always instantiated (visible-toggled)
    }
    function submit(form) {
        if (!root.ready) return
        form.public_share = root.publicShare   // opt-in team flag (#2)
        form.build = root.appBuild             // the feedback app's own version (no environment auto-attached)
        root.sent = true
        root.backend.submit(JSON.stringify(form))
    }
    function sendAnother() {
        qTitle.text = ""; qMsg.text = ""; root.qRating = 0; a2.answer = ""; a3.answer = ""; a4.answer = ""
        root.publicShare = false; root.sent = false
        if (root.ready) root.backend.clearResponse()
    }
    function backToForm() {               // after a refusal: the form keeps what was written
        root.sent = false
        if (root.ready) root.backend.clearResponse()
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
                // The connection matters for Send, so it shows on the form. On the confirmation the
                // response's own state says what happened instead.
                LogosBadge {
                    objectName: "deliveryPill"
                    Layout.alignment: Qt.AlignVCenter
                    visible: !root.sent
                    readonly property var p: Copy.pill(root.status.network, root.status.connection, root.coreReachable, root.status.node)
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
                visible: root.banner.length > 0
                LogosText {
                    id: netT; objectName: "netBanner"
                    anchors.fill: parent; anchors.margins: Theme.spacing.small
                    wrapMode: Text.WordWrap; color: Theme.palette.error; font.pixelSize: 12
                    text: root.banner
                }
            }

            // feedback_core is trying again to start the delivery node
            LogosText {
                objectName: "nodeNote"
                Layout.fillWidth: true
                visible: !root.sent && root.nodeNote.length > 0
                text: root.nodeNote
                color: Theme.palette.textSecondary; font.pixelSize: 12; wrapMode: Text.WordWrap
            }

            // degraded banner
            Rectangle {
                Layout.fillWidth: true; radius: Theme.spacing.radiusSmall
                color: Theme.palette.surface; border.color: Theme.palette.primary; border.width: 1
                Layout.preferredHeight: bannerT.implicitHeight + 2 * Theme.spacing.small
                visible: root.queuedCount > 0 || root.unconfirmedCount > 0
                LogosText {
                    id: bannerT; anchors.fill: parent; anchors.margins: Theme.spacing.small
                    wrapMode: Text.WordWrap; color: Theme.palette.primary; font.pixelSize: 12
                    text: "⏳ " + root.queuedCount + " saved, not sent yet." + (root.unconfirmedCount > 0 ? " " + root.unconfirmedCount + " sent but not confirmed." : "")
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
                LogosTextField { id: qTitle; objectName: "quickTitle"; Layout.fillWidth: true; placeholderText: "Title"
                    onTextChanged: if (text.length > 120) text = text.slice(0, 120) }
                LogosComboBox { id: qTopic; Layout.fillWidth: true; model: root.topics }
                LogosTextArea { id: qMsg; objectName: "quickMessage"; Layout.fillWidth: true; Layout.minimumHeight: 128
                    placeholderText: "What happened? What would you change?"
                    wrapMode: TextArea.Wrap
                    onTextChanged: if (text.length > 2000) text = text.slice(0, 2000) }
                LogosText { text: qMsg.text.length + " / 2000"; color: Theme.palette.textTertiary; font.pixelSize: 11; Layout.alignment: Qt.AlignRight }
                SubmitExtras {}
                LogosButton {
                    Layout.fillWidth: true; variant: LogosButton.Variant.Primary
                    objectName: "quickSend"
                    text: "Send"
                    enabled: root.canSubmit && (qTitle.text.length > 0 || qMsg.text.length > 0)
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
                            objectName: "rating" + (index + 1)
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
                    objectName: "questionnaireSend"
                    text: "Submit"
                    enabled: root.canSubmit && root.qRating > 0
                    onClicked: root.submit({ kind:"questionnaire", answers:{ q1:root.qRating, q2:a2.answer, q3:a3.answer, q4:a4.answer } })
                }
            }

            // ---- confirmation ----
            ColumnLayout {
                Layout.fillWidth: true; spacing: Theme.spacing.medium; visible: root.sent
                LogosText {
                    objectName: "sendState"
                    font.pixelSize: 18; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    // "sent" only once delivery confirmed it (feedback_core's sent event / outbox)
                    text: Copy.sendStateText(root.sendState)
                }
                LogosText {
                    objectName: "deliveredLine"
                    readonly property string line: Copy.deliveredText(root.sendState) || ""
                    text: line; color: Theme.palette.success; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true; visible: line.length > 0
                }
                LogosText {
                    objectName: "sendNote"
                    readonly property string note: root.sendState === "saved" ? Copy.savedNote(root.status)
                                                 : root.sendState === "refused" ? Copy.refusedText(root.refusedCode)
                                                 : ""
                    text: note; color: Theme.palette.textTertiary; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true; visible: note.length > 0
                }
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
                // Not before feedback_core answered the submit: its late answer would fill the new form's state.
                LogosButton { objectName: "sendAnother"; text: "Send another"; variant: LogosButton.Variant.Secondary
                    visible: root.sendState !== "refused" && root.sendState !== "submitting"
                    onClicked: root.sendAnother() }
                // Refused: nothing left this Basecamp; back to the form with what was written.
                LogosButton { objectName: "backToForm"; text: "Back to the form"; variant: LogosButton.Variant.Secondary
                    visible: root.sendState === "refused"
                    onClicked: root.backToForm() }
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
