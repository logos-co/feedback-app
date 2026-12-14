# feedback_ui

The Basecamp **Feedback app**: send feedback on Basecamp from inside Basecamp. Two forms, a quick
report (title, topic, message) and a short questionnaire. Built with the Logos design system;
responsive at 390 / 700 / 1280.

Each response is sealed by **feedback_core** (anonymous `crypto_box_seal` to the Feedback Desk) and
published over **Logos Messaging**. The sender stays anonymous; only the Desk can open a response.

> **📦 Install:** the signed [v0.2.7 release](https://github.com/xAlisher/feedback-app/releases/tag/v0.2.7)
> (`feedback_ui-0.2.7.lgx`, Linux x86-64 + macOS Apple Silicon in one file, ✓ Signed by xAlisher), or from the
> Basecamp apps catalog at https://apps.alisher.xyz. Needs Basecamp 0.4.x with `feedback_core`.
> **v0.2.7:** Basecamp shows the app as **Feedback** in its tabs and sidebar (was `feedback_ui`).
> **v0.2.6:** with no messaging membership, a red **No RLN** chip opens a dialog that hands off to the
> [RLN Membership](https://github.com/xAlisher/rln-basecamp) app; what you write waits and sends by itself.

## Privacy

No contact details are collected. Asking for them would make anyone who mentions their feedback a
target for a fake "support desk" scam, so the field was removed end to end (feedback-bc#21). Both
forms carry:

- a privacy + anti-scam note: *"Your feedback goes to our private Discord channel, visible to the
  Logos team. If you're reporting a bug, include your OS, Basecamp and app/module versions. Please
  don't include any personal data. We'll never DM you about your feedback."*
- an opt-in checkbox, **unchecked by default** ("I'm OK if this feedback is discussed in a public
  channel") — a flag for the team only; every response still goes to the same private Discord channel
  either way, and nothing is sent anywhere else automatically.

No environment is auto-attached: the user types any OS / Basecamp / app / module versions into the
message when they're reporting a bug (the note asks for it). Nothing identifying is ever collected:
no hostname, username, IP, node ID, keys, wallet addresses or file paths. The only field the app adds
is its own version, so feedback ties to a release.

After a submit the confirmation shows a short random **reference code** (e.g. `FB-7K3Q`), included in
the Desk's channel message so the team can quote it when reposting — never asked for, not derived from
any user, device or node identifier, and the anti-scam note on the confirmation says the team will
never ask for it.

Part of a pair:
- **feedback-app** (this repo): the QML UI (`feedback_ui`).
- **feedback_core**: the C++ crypto core it depends on.

The always-on collector (Feedback Desk) and the design spec live in `xAlisher/feedback-bc`.

## Network

The app publishes on the **Logos Messaging testnet** (logos.test, cluster 2). It picks the node config
for the installed `delivery_module` (`net.js`, #24):

- **delivery_module 0.4 and later** (Testnet v0.4, Basecamp 0.4.x): the plain `logos.test` preset,
  which carries the redeployed v0.4 fleet. RLN stays on: `rln_module` gets the node a membership from
  the network's allocator by itself (no wallet; usually a few minutes, sometimes much longer, the first time). Until then a send is
  refused or fails; the app says so in plain words, keeps the feedback saved and retries it.
- **delivery_module 0.3.x**: the preset name left empty and the network spelled out, since 0.3 turns
  its RLN send gate on for the preset *name* `logos.test`.

A pure-QML app can't read `delivery_module/manifest.json` under the 0.4 sandbox, so the app asks the
module instead: `getLocalMixPeerRecord` exists only from 0.4 on and answers "Context not initialized"
before `createNode`, while a 0.3 host has no such method. After `createNode` the node info ids confirm
it (0.4 renamed `MyENR`/`MyPeerId` to `ENR`/`PeerId`).

Basecamp shares one delivery node between apps, and the first app to create it sets its config. If
another app already started it, Feedback reads the node's cluster (from its ENR) and tells the user to
restart Basecamp and open Feedback first when that node is on another network (and, on delivery 0.3,
when it is RLN-gated without a membership). A response counts as sent only when delivery confirms it
(`messagePropagated` / `messageSent`); anything unconfirmed stays queued or is shown as unconfirmed.

If the user restarts and another app still starts messaging first (for example once Basecamp
starts delivery at launch, logos-co/logos-basecamp#275), Feedback notices: each Basecamp run creates a
node with a fresh peer id, so being blocked again on a *different* node means the restart didn't help.
The banner then stops advising a restart and says what would let Feedback send. (#6)

### No messaging membership yet (0.2.6)

On delivery_module 0.4 a send needs this Basecamp's Messaging RLN membership. The node gets one by
itself, usually within minutes. While it has none, a red **No RLN** chip sits in the header next to the
delivery badge. Tapping it opens a short dialog: why feedback can't go yet, that nothing is lost (the
response waits and sends by itself), and **Open RLN Membership**. That button raises
`basecamp.apps.launch` for `rln_ui`: the shell opens the RLN Membership app, or offers to install it
from a repository you've added (it's in the apps catalog at apps.alisher.xyz). That app explains why
there's no membership and what to do, including funding the node's account when the free route failed.
Same pattern as the LEZ app's "node offline" chip and dialog.

Feedback only reads whether the membership is active: `delivery_module.rlnState` (already polled) and
`rln_module.get_membership_state(registry, identifier)` for the Messaging registry the node names, only
on delivery 0.4 once its node is up. The chip shows only when that read says "not active"; never for
unknown, unreadable or a network without RLN. Nothing is registered, funded or started. (0.2.3 and
0.2.4 carried a port of the RLN app's whole status view; 0.2.5 handed that to the app itself.)

### Release check

On a Basecamp release that mentions autostart, restoring open apps, or delivery bring-up: launch with
Chat installed, open nothing, and call `delivery_module.getConnectionStatus`. "Module not connected" or
"Context not initialized" means nobody owns the node at launch, so "open Feedback first" still works.
If a node already exists at launch, the loop guard above shows the fallback; consider changing the
first-time text too.

## Tests

`node --test test/` checks the network logic in `net.js` against values captured from live probes, and
the RLN parser in `rln.js` (`test/rln.test.mjs`: every case of `rln_ui`'s parser tests, real Testnet v0.4
answers in `test/fixtures/`, plus the badge summary and the wait note).

## Dependencies

- `feedback_core` (sealing)
- `delivery_module` (Logos Messaging)

## Deep link

Opens via the `feedback.open` intent carrying `{ topic }`, so the home "Share Feedback" tile (and
other apps) can open the app with a topic preselected.

## Files

- `Main.qml` — the view
- `net.js` — network config, node detection and send state (no Qt APIs; tested in `test/`)
- `rln.js`: RLN membership status: the two answers into rows, the badge and the wait note (no Qt APIs; tested in `test/`)
- `metadata.json` / `manifest.json` — the `ui_qml` module descriptor (`pluginType: qml`)
- `feedback.png` — tile icon

## Notes

Today the UI talks to core modules directly from QML (`logos.callModule`, and `logos.callModuleAsync`
for the RLN read). Basecamp 0.4 is moving apps to a `"backend": "module"` backend (a view with that
backend gets no `callModule` at all). A planned follow-up moves
the connect/seal/send orchestration into `feedback_core` and exposes a single `submitFeedback()` to
QML, so the UI only calls its own backend. Tracked with the rest of the Feedback work in
logos-co/ecosystem#273.
