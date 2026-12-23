// Unit tests for src/ResponseState.*: what the screen says about the response it shows. Nothing
// reads "sent" unless feedback_core's outbox says delivery confirmed it. Run: tests/run.sh
#include "ResponseState.h"

#include <QJsonDocument>
#include <QJsonObject>

#include <cstdio>

using namespace fbui;

static int failures = 0, checks = 0;
#define CHECK_EQ(a, b)                                                                                   \
    do {                                                                                                 \
        ++checks;                                                                                        \
        const QString _a = (a), _b = (b);                                                                \
        if (_a != _b) {                                                                                  \
            std::fprintf(stderr, "FAIL %s:%d: %s\n  got:  %s\n  want: %s\n", __FILE__, __LINE__, #a,     \
                         qPrintable(_a), qPrintable(_b));                                                \
            ++failures;                                                                                  \
        }                                                                                                \
    } while (0)

static QJsonObject st(const char* json) { return QJsonDocument::fromJson(json).object(); }

int main()
{
    // the outbox, mapped
    const QJsonObject s = st(R"({"outbox":{"a":"queued","b":"sending","c":"sent","d":"unconfirmed","e":"sideways"}})");
    CHECK_EQ(fromStatus(s, "a", "sending"), "saved");
    CHECK_EQ(fromStatus(s, "b", "saved"), "sending");
    CHECK_EQ(fromStatus(s, "c", "sending"), "sent");
    CHECK_EQ(fromStatus(s, "d", "sending"), "unconfirmed");
    // not named, unreadable, or nothing on screen: keep what the screen says
    CHECK_EQ(fromStatus(s, "e", "sending"), "sending");
    CHECK_EQ(fromStatus(s, "zz", "saved"), "saved");
    CHECK_EQ(fromStatus(st("{}"), "a", "sending"), "sending");
    CHECK_EQ(fromStatus(s, "", ""), "");

    // submit answers
    Submitted r = fromSubmit(R"({"ok":true,"id":"x1","ref":"FB-AB89","state":"sending"})");
    CHECK_EQ(r.state, "sending");
    CHECK_EQ(r.id, "x1");
    CHECK_EQ(r.ref, "FB-AB89");
    r = fromSubmit(R"({"ok":true,"id":"x2","ref":"FB-CD23","state":"queued"})");
    CHECK_EQ(r.state, "saved");
    // refusals: feedback_core's code is passed on; anything unreadable is a refusal, never a send
    r = fromSubmit(R"({"ok":false,"error":"too_long:title"})");
    CHECK_EQ(r.state, "refused");
    CHECK_EQ(r.refusedCode, "too_long:title");
    CHECK_EQ(r.id, "");
    CHECK_EQ(fromSubmit(R"({"ok":false})").refusedCode, "refused");
    CHECK_EQ(fromSubmit("").refusedCode, "unreadable");
    CHECK_EQ(fromSubmit("not json").state, "refused");
    CHECK_EQ(fromSubmit(R"({"ok":true,"state":"sending"})").refusedCode, "unreadable");       // no id
    CHECK_EQ(fromSubmit(R"({"ok":true,"id":"x","state":"sent"})").state, "refused");          // never sent at once
    CHECK_EQ(fromSubmit(R"({"ok":"yes","id":"x","state":"sending"})").state, "refused");

    std::printf("%d checks, %d failed\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
