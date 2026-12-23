#include "ResponseState.h"

#include <QJsonDocument>

namespace fbui {

namespace {
QString screenState(const QString& outbox)
{
    if (outbox == QLatin1String("queued")) return QStringLiteral("saved");
    if (outbox == QLatin1String("sending") || outbox == QLatin1String("sent") || outbox == QLatin1String("unconfirmed"))
        return outbox;
    return {};
}
}  // namespace

QString fromStatus(const QJsonObject& status, const QString& id, const QString& current)
{
    if (id.isEmpty()) return current;
    const QString s = screenState(status.value(QLatin1String("outbox")).toObject().value(id).toString());
    return s.isEmpty() ? current : s;
}

Submitted fromSubmit(const QString& answer)
{
    const QJsonDocument d = QJsonDocument::fromJson(answer.toUtf8());
    const QJsonObject o = d.object();
    if (!d.isObject() || !o.value(QLatin1String("ok")).isBool())
        return {QStringLiteral("refused"), {}, {}, QStringLiteral("unreadable")};
    if (!o.value(QLatin1String("ok")).toBool()) {
        const QString e = o.value(QLatin1String("error")).toString();
        return {QStringLiteral("refused"), {}, {}, e.isEmpty() ? QStringLiteral("refused") : e};
    }
    const QString id = o.value(QLatin1String("id")).toString();
    const QString state = screenState(o.value(QLatin1String("state")).toString());
    if (id.isEmpty() || state.isEmpty() || state == QLatin1String("sent"))  // sent never comes from a submit
        return {QStringLiteral("refused"), {}, {}, QStringLiteral("unreadable")};
    return {state, id, o.value(QLatin1String("ref")).toString(), {}};
}

}  // namespace fbui
