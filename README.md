# feedback_ui

The Basecamp **Feedback app**: send feedback on Basecamp from inside Basecamp. Two forms, a quick
report (title, topic, message) and a short questionnaire. Built with the Logos design system;
responsive at 390 / 700 / 1280.

Each response is sealed by **feedback_core** (anonymous `crypto_box_seal` to the Feedback Desk) and
published over **Logos Messaging**. The sender stays anonymous; only the Desk can open a response.

From 0.3.0 the app is a QML view with a `"backend": "module"` backend, and **feedback_core** does all
the work behind the screen. The view renders state and sends what the user did; it calls no module.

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
  channel"): a flag for the team only; every response still goes to the same private Discord channel
  either way, and nothing is sent anywhere else automatically.

No environment is auto-attached: the user types any OS / Basecamp / app / module versions into the
message when they're reporting a bug (the note asks for it). Nothing identifying is ever collected:
no hostname, username, IP, node ID, keys, wallet addresses or file paths. The only field the app adds
is its own version, so feedback ties to a release.

After a submit the confirmation shows a short random **reference code** (e.g. `FB-7K3Q`), included in
the Desk's channel message so the team can quote it when reposting: never asked for, not derived from
any user, device or node identifier, and the anti-scam note on the confirmation says the team will
never ask for it.

Part of a pair:
- **feedback-app** (this repo): the app, `feedback_ui` (QML view + backend module).
- **feedback_core** (`logos-co/feedback-module`): the core module behind it.

The always-on collector (Feedback Desk) and the design spec live in `xAlisher/feedback-bc`.

## How it is built (0.3.0)

```
src/qml/Main.qml  --user actions-->  feedback_ui_backend  --typed calls-->  feedback_core  -->  delivery_module
      ^                                (src/FeedbackUiBackend.*)              (status, submit,     rln_module
      +------- properties (status, sendState, sentRef, refusedCode) <------   events)
```

- **The view** (`src/qml/Main.qml`) binds to the backend's properties and calls its slots
  (`submit(form)`, `clearResponse()`). Its words live in `src/qml/copy.js`. It answers
  the `feedback.open` intent and raises `basecamp.apps.launch` for the RLN Membership app.
- **The backend** (`src/feedback_ui.rep`, `src/FeedbackUiBackend.*`) runs as the core module
  `feedback_ui_backend`. Its one dependency is `feedback_core`: it mirrors `feedback_core.status()`
  (its `status_changed` event, with a 3 s read as backup), passes the user's actions on, and keeps the
  state of the response on screen (`src/ResponseState.*`). If feedback_core doesn't answer, the state
  is unknown: the pill says "Checking delivery…" and Send stays closed.
- **feedback_core** owns the delivery node (creates it with the `logos.test` preset, or adopts the one
  another app made), checks and seals each response, sends it, counts it sent only when delivery
  confirms it, keeps refused or failed responses in a queue in its data folder and retries them, and
  reads the RLN membership. Its contract is `contracts/feedback_core.lidl` here (from feedback-module's `src/feedback_core_impl.h`).

`manifest.json` is generated at packaging from `metadata.json` and is not committed.

## Network

The app publishes on the **Logos Messaging testnet** (logos.test, cluster 2) with delivery_module 0.4
and later (Testnet v0.4, Basecamp 0.4.x). RLN stays on: `rln_module` gets the node a membership from
the network's allocator by itself (usually a few minutes, sometimes much longer, the first time).
Until then a send is refused or fails; the app says so in plain words, keeps the feedback saved and
retries it.

Basecamp shares one delivery node between apps, and the first app to create it sets its config. If
another app already started it, feedback_core reads the node's cluster (from its ENR) and the app
tells the user to restart Basecamp and open Feedback first when that node is on another network. A
response counts as sent only when delivery confirms it (`messagePropagated` / `messageSent`);
anything unconfirmed stays queued or is shown as unconfirmed.

If the user restarts and another app still starts messaging first, feedback_core notices: each
Basecamp run creates a node with a fresh peer id, so being blocked again on a *different* node means
the restart didn't help. The banner then stops advising a restart and says what would let Feedback
send. (#6)

### No messaging membership yet

While this Basecamp has no Messaging RLN membership, a red **No RLN** chip sits in the header next to
the delivery badge. Tapping it opens a short dialog: why feedback can't go yet, that nothing is lost,
**Open RLN Membership** (raises `basecamp.apps.launch` for `rln_ui`: the shell opens the RLN
Membership app or offers to install it). The membership itself comes from rln_module; Feedback only
reads it.

The chip shows only when feedback_core read the membership and it is not active; never for unknown,
unreadable or a network without RLN.

## Tests

`tests/run.sh` builds and runs the backend's response-state test (C++, Qt Core) and the wording tests
(`node --test tests/`). The network, RLN and queue logic moved to feedback_core with its
tests (feedback-module `tests/`).

## Build

```
nix build .#lgx-portable     # the .lgx, Linux x86-64
```

## Dependencies

- `feedback_core` >= 0.3.0 (which depends on `delivery_module` >= 0.4.0 and `rln_module` >= 0.20.0)

## Deep link

Opens via the `feedback.open` intent carrying `{ topic }`, so the home "Share Feedback" tile (and
other apps) can open the app with a topic preselected. A topic the app doesn't list is ignored.

## Files

- `metadata.json`: the module descriptor (`provides` and `uses` intents, backend, codegen)
- `src/qml/Main.qml`: the view; `src/qml/copy.js`: its wording
- `src/feedback_ui.rep`, `src/FeedbackUiBackend.*`, `src/ResponseState.*`: the backend
- `contracts/feedback_core.lidl`: feedback_core's contract as the backend calls it
- `src/icons/feedback.png`: tile icon
- `tests/`: unit tests
