#include "FeedbackUiBackend.h"

#include "ResponseState.h"
#include "logos_sdk.h"  // generated: modules().feedback_core

#include <QJsonDocument>
#include <QTimer>

namespace {

// feedback_core answers status/submit/ask from its own state; it never waits on the network.
const Timeout kCoreTimeout{15 * 1000};
// Events carry every change; the poll backs them up (an event can be missed while feedback_core
// starts over) and tells whether feedback_core answers at all.
constexpr int kRefreshMs = 3000;

}  // namespace

FeedbackUiBackend::FeedbackUiBackend(QObject* parent)
    : FeedbackUiBackendSimpleSource(parent)
{
}

void FeedbackUiBackend::onContextReady()
{
    modules().feedback_core.onStatus_changed([this](const QString& statusJson) {
        QMetaObject::invokeMethod(this, [this, statusJson] { showStatus(statusJson); }, Qt::QueuedConnection);
    });
    modules().feedback_core.onSent([this](const QString& id) {
        QMetaObject::invokeMethod(this, [this, id] {
            if (!id.isEmpty() && id == m_currentId) setSendState(QStringLiteral("sent"));
        }, Qt::QueuedConnection);
    });
    modules().feedback_core.onFailed([this](const QString& id, const QString&) {
        // Queued again with the reason, which the next status carries.
        QMetaObject::invokeMethod(this, [this, id] {
            if (!id.isEmpty() && id == m_currentId) setSendState(QStringLiteral("saved"));
            refresh();
        }, Qt::QueuedConnection);
    });
    m_timer = new QTimer(this);
    m_timer->setInterval(kRefreshMs);
    connect(m_timer, &QTimer::timeout, this, [this] { refresh(); });
    m_timer->start();
    refresh();
}

void FeedbackUiBackend::refresh()
{
    if (!isContextReady() || m_reading) return;
    m_reading = true;
    modules().feedback_core.statusAsyncResult(
        [this](logos::AsyncResult<QString> r) {
            m_reading = false;
            if (!r.ok()) {
                setCoreReachable(false);  // unknown: the view says "Checking" and keeps Send closed
                return;
            }
            showStatus(r.value);
        },
        kCoreTimeout);
}

void FeedbackUiBackend::showStatus(const QString& statusJson)
{
    const QJsonDocument d = QJsonDocument::fromJson(statusJson.toUtf8());
    if (!d.isObject()) return;
    setStatus(d.object().toVariantMap());
    setCoreReachable(true);
    if (sendState() != QLatin1String("refused") && sendState() != QLatin1String("submitting"))
        setSendState(fbui::fromStatus(d.object(), m_currentId, sendState()));
}

void FeedbackUiBackend::submit(QString form)
{
    if (sendState() == QLatin1String("submitting")) return;  // one at a time
    m_currentId.clear();
    setSentRef(QString());
    setRefusedCode(QString());
    setSendState(QStringLiteral("submitting"));
    modules().feedback_core.submitAsyncResult(
        form,
        [this](logos::AsyncResult<QString> r) {
            if (!r.ok()) {
                setRefusedCode(QStringLiteral("unreachable"));
                setSendState(QStringLiteral("refused"));
                return;
            }
            const fbui::Submitted s = fbui::fromSubmit(r.value);
            m_currentId = s.id;
            setSentRef(s.ref);
            setRefusedCode(s.refusedCode);
            setSendState(s.state);
            refresh();
        },
        kCoreTimeout);
}

void FeedbackUiBackend::clearResponse()
{
    m_currentId.clear();
    setSentRef(QString());
    setRefusedCode(QString());
    setSendState(QString());
}
