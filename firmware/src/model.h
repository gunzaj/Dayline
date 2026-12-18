// What the Mac last said, and the clock derived from it. No hardware here:
// the simulator in sim/ compiles this file as it is.
#pragma once

#include <stddef.h>
#include <stdint.h>

namespace dayline {

enum class Mode { Off, Confirm, Session, NotStarted, Ended, Due, Focus, Waiting, Snoozed, Idle };

struct Status {
    bool valid = false;
    uint32_t receivedMs = 0;  // dayline_millis() when the line arrived
    int64_t time = 0;         // the Mac's clock then, Unix seconds
    int32_t tz = 0;           // seconds east of UTC
    Mode mode = Mode::Idle;
    char title[48] = "";
    char detail[72] = "";
    bool overdue = false;
    int snoozesLeft = 0;
    int breaksDone = 0;
    int breaksGoal = 0;

    bool hasBreak = false;
    int64_t breakAt = 0;
    char breakName[48] = "";
    bool breakIsBreathing = false;

    bool hasMeeting = false;
    int64_t meetingStart = 0;
    int64_t meetingEnd = 0;
    char meetingName[48] = "";

    bool hasSession = false;
    char sessionName[48] = "";
    int sessionLength = 0;
    int sessionRemaining = 0;  // at receivedMs
    int sessionElapsed = 0;    // active seconds at receivedMs
    bool sessionPaused = false;
    bool sessionIsBreathing = false;
    int breath[4] = {4, 4, 4, 4};

    bool hasFocus = false;
    int64_t focusUntil = 0;

    // Seconds since the line arrived, as a fraction.
    double age(uint32_t nowMs) const { return (uint32_t)(nowMs - receivedMs) / 1000.0; }
    int64_t now(uint32_t nowMs) const { return time + (int64_t)age(nowMs); }
    int remaining(uint32_t nowMs) const;
    double breathElapsed(uint32_t nowMs) const;
};

// Reads one status line. False, leaving `out` untouched, when it is not one.
bool parseStatus(const char *line, size_t length, uint32_t nowMs, Status &out);

// Where the breathing dot is: phase 0-3, whole seconds left in it, and how
// far round the square (0 to 1). The same sum as BreathMoment on the Mac.
struct BreathMoment {
    int phase;
    int secondsLeft;
    double progress;
};
BreathMoment breathMoment(double elapsed, const int pattern[4]);

// "14:05" for a Unix time in the status's zone.
void formatClock(int64_t unixSeconds, int32_t tz, char *out, size_t size);
// "45 s", "12 min", "1 h 05".
void formatSpan(int64_t seconds, char *out, size_t size);
// "2:05" or "1:02:05".
void formatTimer(int seconds, char *out, size_t size);

}  // namespace dayline
