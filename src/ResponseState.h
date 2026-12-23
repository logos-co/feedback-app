#pragma once

// What the screen says about the response it shows, from feedback_core's status and events.
// Plain Qt Core, so tests/response_state_test.cpp checks it alone; FeedbackUiBackend calls it.
#include <QJsonObject>
#include <QString>

namespace fbui {

// The outbox entry for `id` in a status snapshot -> sendState: sending | sent | unconfirmed |
// saved, or `current` when the snapshot doesn't name it (an older snapshot, or another session).
QString fromStatus(const QJsonObject& status, const QString& id, const QString& current);

// feedback_core.submit's answer (JSON text) -> {state, ref, id, refused code}.
struct Submitted {
    QString state;  // sending | saved | refused
    QString id;
    QString ref;
    QString refusedCode;
};
Submitted fromSubmit(const QString& answer);

}  // namespace fbui
