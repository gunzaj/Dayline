#include "model.h"

#include <ArduinoJson.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

namespace dayline {

static void copyText(char *out, size_t size, const char *text) {
    if (!text) text = "";
    strncpy(out, text, size - 1);
    out[size - 1] = '\0';
}

static Mode modeNamed(const char *name) {
    static const struct {
        const char *name;
        Mode mode;
    } table[] = {
        {"off", Mode::Off},         {"confirm", Mode::Confirm}, {"session", Mode::Session},
        {"notStarted", Mode::NotStarted}, {"ended", Mode::Ended},     {"due", Mode::Due},
        {"focus", Mode::Focus},     {"waiting", Mode::Waiting}, {"snoozed", Mode::Snoozed},
        {"idle", Mode::Idle},
    };
    for (const auto &row : table) {
        if (name && strcmp(name, row.name) == 0) return row.mode;
    }
    return Mode::Idle;
}

int Status::remaining(uint32_t nowMs) const {
    if (!hasSession) return 0;
    if (sessionPaused) return sessionRemaining;
    int left = sessionRemaining - (int)age(nowMs);
    return left < 0 ? 0 : left;
}

double Status::breathElapsed(uint32_t nowMs) const {
    return sessionElapsed + (sessionPaused ? 0.0 : age(nowMs));
}

bool parseStatus(const char *line, size_t length, uint32_t nowMs, Status &out) {
    JsonDocument doc;
    if (deserializeJson(doc, line, length)) return false;
    if (!doc["v"].is<int>() || !doc["t"].is<long long>() || !doc["m"].is<const char *>()) return false;

    Status s;
    s.valid = true;
    s.receivedMs = nowMs;
    s.time = doc["t"].as<long long>();
    s.tz = doc["tz"] | 0;
    s.mode = modeNamed(doc["m"]);
    copyText(s.title, sizeof s.title, doc["ti"] | "");
    copyText(s.detail, sizeof s.detail, doc["de"] | "");
    s.overdue = (doc["od"] | 0) != 0;
    s.snoozesLeft = doc["sn"] | 0;
    s.breaksDone = doc["bd"] | 0;
    s.breaksGoal = doc["bg"] | 0;

    JsonObjectConst next = doc["bk"];
    if (!next.isNull()) {
        s.hasBreak = true;
        s.breakAt = next["at"] | 0LL;
        copyText(s.breakName, sizeof s.breakName, next["n"] | "Break");
        s.breakIsBreathing = (next["br"] | 0) != 0;
    }
    JsonObjectConst meeting = doc["mt"];
    if (!meeting.isNull()) {
        s.hasMeeting = true;
        s.meetingStart = meeting["s"] | 0LL;
        s.meetingEnd = meeting["e"] | 0LL;
        copyText(s.meetingName, sizeof s.meetingName, meeting["n"] | "Meeting");
    }
    JsonObjectConst session = doc["se"];
    if (!session.isNull()) {
        s.hasSession = true;
        copyText(s.sessionName, sizeof s.sessionName, session["n"] | "Break");
        s.sessionLength = session["len"] | 1;
        if (s.sessionLength < 1) s.sessionLength = 1;
        s.sessionRemaining = session["rem"] | 0;
        s.sessionElapsed = session["el"] | 0;
        s.sessionPaused = (session["p"] | 0) != 0;
        JsonArrayConst pattern = session["br"];
        if (!pattern.isNull() && pattern.size() == 4) {
            s.sessionIsBreathing = true;
            for (int i = 0; i < 4; i++) {
                int seconds = pattern[i] | 4;
                s.breath[i] = seconds < 1 ? 1 : seconds;
            }
        }
    }
    if (doc["fo"].is<long long>()) {
        s.hasFocus = true;
        s.focusUntil = doc["fo"].as<long long>();
    }
    out = s;
    return true;
}

BreathMoment breathMoment(double elapsed, const int pattern[4]) {
    double cycle = 0;
    for (int i = 0; i < 4; i++) cycle += pattern[i] < 1 ? 1 : pattern[i];
    double position = fmod(elapsed < 0 ? 0 : elapsed, cycle);
    int index = 3;
    double start = 0;
    for (int i = 0; i < 4; i++) {
        double end = start + (pattern[i] < 1 ? 1 : pattern[i]);
        if (position < end) {
            index = i;
            break;
        }
        start = end;
    }
    double duration = pattern[index] < 1 ? 1 : pattern[index];
    double within = position - start;
    if (within < 0) within = 0;
    if (within > duration) within = duration;
    int left = (int)ceil(duration - within);
    return {index, left < 1 ? 1 : left, (index + within / duration) / 4.0};
}

void formatClock(int64_t unixSeconds, int32_t tz, char *out, size_t size) {
    int64_t local = unixSeconds + tz;
    int64_t day = ((local % 86400) + 86400) % 86400;
    snprintf(out, size, "%02d:%02d", (int)(day / 3600), (int)(day % 3600 / 60));
}

void formatSpan(int64_t seconds, char *out, size_t size) {
    if (seconds < 0) seconds = 0;
    if (seconds < 60) {
        snprintf(out, size, "%d s", (int)seconds);
    } else if (seconds < 3600) {
        // Rounded up, like the Mac: "in 2 min" until it is due.
        snprintf(out, size, "%d min", (int)((seconds + 59) / 60));
    } else {
        int minutes = (int)((seconds + 59) / 60);
        snprintf(out, size, "%d h %02d", minutes / 60, minutes % 60);
    }
}

void formatTimer(int seconds, char *out, size_t size) {
    if (seconds < 0) seconds = 0;
    if (seconds >= 3600) {
        snprintf(out, size, "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60);
    } else {
        snprintf(out, size, "%d:%02d", seconds / 60, seconds % 60);
    }
}

}  // namespace dayline
