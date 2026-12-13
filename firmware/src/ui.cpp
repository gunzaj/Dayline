#include "ui.h"

#include <lvgl.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

namespace dayline {

namespace {

const lv_coord_t kSize = 466;
const uint32_t kInk = 0xF2F2F7;
const uint32_t kMuted = 0x8E8E93;
const uint32_t kLine = 0x2C2C2E;
const uint32_t kAccent = 0xF7931A;  // Dayline's primary-button orange
const uint32_t kAlert = 0xFF453A;
// No status for this long means the Mac is asleep or gone, link or not.
const double kStaleSeconds = 75;

CommandSender sendCommand = nullptr;
Status current;
bool attention = false;
bool busy = false;

enum class Panel { Pages, Wait, Due, Session, Breath, Confirm };
Panel shown = Panel::Pages;

lv_obj_t *tiles;
lv_obj_t *tile[4];
lv_obj_t *dots[4];

// Now
lv_obj_t *nowRing, *nowCaption, *nowClock, *nowTitle, *nowSub, *nowFooter, *nowStartDay;
// Meeting
lv_obj_t *meetCaption, *meetTitle, *meetTime, *meetCountdown;
// Break
lv_obj_t *breakCaption, *breakTitle, *breakWhen, *breakStart;
// Actions
lv_obj_t *actBreathe, *actFocus, *actFocusLabel, *actStartDay;

lv_obj_t *waitPanel, *waitClock, *waitText;
lv_obj_t *duePanel, *dueCaption, *dueTitle, *dueDetail, *dueSnooze, *dueSnoozeLabel, *dueSkip;
lv_obj_t *sessionPanel, *sessionRing, *sessionName, *sessionTimer, *sessionState, *sessionPauseLabel;
lv_obj_t *breathPanel, *breathTrail, *breathDot, *breathPhase, *breathCount, *breathLeft, *breathPauseLabel;
lv_obj_t *confirmPanel, *confirmTitle, *confirmDetail;

// The breathing square: a rounded square walked clockwise from the middle
// of its top-left corner, so each side is one phase.
const int kPathPoints = 240;
const float kSquareSide = 230;
const float kSquareCorner = 23;
const float kSquareCx = 233;
const float kSquareCy = 203;
lv_point_t squarePath[kPathPoints + 1];
lv_point_t trailPath[kPathPoints + 2];

void pointOnSquare(double progress, float &x, float &y) {
    const float r = kSquareCorner;
    const float straight = kSquareSide - 2 * r;
    const float quarterArc = (float)(M_PI / 2) * r;
    const float quarter = straight + quarterArc;
    progress -= floor(progress);
    float distance = (float)progress * 4 * quarter;
    int side = (int)(distance / quarter);
    if (side > 3) side = 3;
    float d = distance - side * quarter;
    // Along the top side: half a corner, the straight, half the next corner.
    float lx, ly;
    const float half = quarterArc / 2;
    if (d < half) {
        float angle = (float)(M_PI / 4) * (1 - d / half);  // 45 degrees down to 0
        lx = r - r * sinf(angle);
        ly = r - r * cosf(angle);
    } else if (d < half + straight) {
        lx = r + (d - half);
        ly = 0;
    } else {
        float angle = (float)(M_PI / 4) * ((d - half - straight) / half);
        lx = kSquareSide - r + r * sinf(angle);
        ly = r - r * cosf(angle);
    }
    // Turn the top side into the side this quarter runs along.
    const float c = kSquareSide / 2;
    float px = lx - c, py = ly - c;
    for (int i = 0; i < side; i++) {
        float nx = -py, ny = px;
        px = nx;
        py = ny;
    }
    x = kSquareCx + px;
    y = kSquareCy + py;
}

void setText(lv_obj_t *label, const char *text) {
    if (strcmp(lv_label_get_text(label), text) != 0) lv_label_set_text(label, text);
}

void setHidden(lv_obj_t *obj, bool hidden) {
    if (lv_obj_has_flag(obj, LV_OBJ_FLAG_HIDDEN) == hidden) return;
    if (hidden) {
        lv_obj_add_flag(obj, LV_OBJ_FLAG_HIDDEN);
    } else {
        lv_obj_clear_flag(obj, LV_OBJ_FLAG_HIDDEN);
    }
}

void setColor(lv_obj_t *label, uint32_t color) {
    lv_obj_set_style_text_color(label, lv_color_hex(color), 0);
}

lv_obj_t *makeLabel(lv_obj_t *parent, const lv_font_t *font, uint32_t color, lv_coord_t y,
                    lv_coord_t width, const char *text = "") {
    lv_obj_t *label = lv_label_create(parent);
    lv_obj_set_width(label, width);
    lv_label_set_long_mode(label, LV_LABEL_LONG_WRAP);
    lv_obj_set_style_text_align(label, LV_TEXT_ALIGN_CENTER, 0);
    lv_obj_set_style_text_font(label, font, 0);
    lv_obj_set_style_text_color(label, lv_color_hex(color), 0);
    lv_label_set_text(label, text);
    lv_obj_align(label, LV_ALIGN_CENTER, 0, y);
    return label;
}

lv_obj_t *makeCaption(lv_obj_t *parent, lv_coord_t y, const char *text = "") {
    lv_obj_t *label = makeLabel(parent, &lv_font_montserrat_18, kMuted, y, 260, text);
    lv_obj_set_style_text_letter_space(label, 2, 0);
    return label;
}

void onCommandButton(lv_event_t *event) {
    const char *json = (const char *)lv_event_get_user_data(event);
    if (sendCommand && json) sendCommand(json);
}

void onPauseButton(lv_event_t *) {
    if (sendCommand) sendCommand(current.sessionPaused ? "{\"c\":\"resume\"}" : "{\"c\":\"pause\"}");
}

void onFocusButton(lv_event_t *) {
    if (sendCommand) sendCommand(current.hasFocus ? "{\"c\":\"focusOff\"}" : "{\"c\":\"focus\",\"min\":60}");
}

lv_obj_t *makeButton(lv_obj_t *parent, const char *text, bool primary, lv_coord_t x, lv_coord_t y,
                     lv_coord_t width, lv_event_cb_t handler, const char *command,
                     lv_obj_t **labelOut = nullptr) {
    lv_obj_t *button = lv_btn_create(parent);
    lv_obj_set_size(button, width, 56);
    lv_obj_align(button, LV_ALIGN_CENTER, x, y);
    lv_obj_set_style_radius(button, 28, 0);
    lv_obj_set_style_shadow_width(button, 0, 0);
    lv_obj_set_style_bg_color(button, lv_color_hex(primary ? kAccent : kLine), 0);
    lv_obj_set_style_bg_color(button, lv_color_hex(primary ? 0xC9740F : 0x48484A), LV_STATE_PRESSED);
    // A little more to hit than to see, for a finger on a small round screen.
    lv_obj_set_ext_click_area(button, 8);
    lv_obj_add_event_cb(button, handler, LV_EVENT_CLICKED, (void *)command);
    lv_obj_t *label = lv_label_create(button);
    lv_obj_set_style_text_font(label, &lv_font_montserrat_22, 0);
    lv_obj_set_style_text_color(label, lv_color_hex(primary ? 0x000000 : kInk), 0);
    lv_label_set_text(label, text);
    lv_obj_center(label);
    if (labelOut) *labelOut = label;
    return button;
}

lv_obj_t *makeRing(lv_obj_t *parent) {
    lv_obj_t *arc = lv_arc_create(parent);
    lv_obj_set_size(arc, 446, 446);
    lv_obj_center(arc);
    lv_arc_set_rotation(arc, 270);
    lv_arc_set_bg_angles(arc, 0, 360);
    lv_arc_set_range(arc, 0, 1000);
    lv_arc_set_value(arc, 0);
    lv_obj_remove_style(arc, nullptr, LV_PART_KNOB);
    lv_obj_clear_flag(arc, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_set_style_arc_width(arc, 8, LV_PART_MAIN);
    lv_obj_set_style_arc_color(arc, lv_color_hex(kLine), LV_PART_MAIN);
    lv_obj_set_style_arc_width(arc, 8, LV_PART_INDICATOR);
    lv_obj_set_style_arc_color(arc, lv_color_hex(kAccent), LV_PART_INDICATOR);
    return arc;
}

void setRing(lv_obj_t *arc, int value) {
    if (value < 0) value = 0;
    if (value > 1000) value = 1000;
    if (lv_arc_get_value(arc) != value) lv_arc_set_value(arc, value);
}

void plain(lv_obj_t *obj) {
    lv_obj_remove_style_all(obj);
    lv_obj_set_size(obj, kSize, kSize);
    lv_obj_set_pos(obj, 0, 0);
    lv_obj_clear_flag(obj, LV_OBJ_FLAG_SCROLLABLE);
}

lv_obj_t *makePanel(lv_obj_t *parent) {
    lv_obj_t *panel = lv_obj_create(parent);
    plain(panel);
    lv_obj_set_style_bg_color(panel, lv_color_black(), 0);
    lv_obj_set_style_bg_opa(panel, LV_OPA_COVER, 0);
    lv_obj_add_flag(panel, LV_OBJ_FLAG_HIDDEN);
    return panel;
}

void onTileChanged(lv_event_t *) {
    lv_obj_t *active = lv_tileview_get_tile_act(tiles);
    for (int i = 0; i < 4; i++) {
        lv_obj_set_style_bg_color(dots[i], lv_color_hex(tile[i] == active ? kInk : 0x48484A), 0);
    }
}

void buildPages(lv_obj_t *screen) {
    tiles = lv_tileview_create(screen);
    lv_obj_set_size(tiles, kSize, kSize);
    lv_obj_set_style_bg_color(tiles, lv_color_black(), 0);
    lv_obj_set_scrollbar_mode(tiles, LV_SCROLLBAR_MODE_OFF);
    for (int i = 0; i < 4; i++) {
        lv_dir_t dir = (lv_dir_t)((i > 0 ? LV_DIR_LEFT : 0) | (i < 3 ? LV_DIR_RIGHT : 0));
        tile[i] = lv_tileview_add_tile(tiles, i, 0, dir);
        lv_obj_clear_flag(tile[i], LV_OBJ_FLAG_SCROLLABLE);
    }
    lv_obj_add_event_cb(tiles, onTileChanged, LV_EVENT_VALUE_CHANGED, nullptr);

    for (int i = 0; i < 4; i++) {
        dots[i] = lv_obj_create(screen);
        lv_obj_remove_style_all(dots[i]);
        lv_obj_set_size(dots[i], 8, 8);
        lv_obj_set_style_radius(dots[i], 4, 0);
        lv_obj_set_style_bg_opa(dots[i], LV_OPA_COVER, 0);
        lv_obj_set_style_bg_color(dots[i], lv_color_hex(i == 0 ? kInk : 0x48484A), 0);
        lv_obj_align(dots[i], LV_ALIGN_CENTER, (i * 2 - 3) * 9, 200);
    }

    // Now: the clock, what is next, and the day's breaks as a ring.
    nowRing = makeRing(tile[0]);
    nowCaption = makeCaption(tile[0], -135);
    nowClock = makeLabel(tile[0], &lv_font_montserrat_48, kInk, -80, 300);
    nowTitle = makeLabel(tile[0], &lv_font_montserrat_28, kInk, 0, 340);
    nowSub = makeLabel(tile[0], &lv_font_montserrat_28, kAccent, 72, 320);
    nowFooter = makeLabel(tile[0], &lv_font_montserrat_18, kMuted, 150, 240);
    nowStartDay = makeButton(tile[0], "Start day", true, 0, 80, 200, onCommandButton, "{\"c\":\"startDay\"}");

    meetCaption = makeCaption(tile[1], -135);
    meetTitle = makeLabel(tile[1], &lv_font_montserrat_28, kInk, -50, 340);
    meetTime = makeLabel(tile[1], &lv_font_montserrat_22, kMuted, 35, 320);
    meetCountdown = makeLabel(tile[1], &lv_font_montserrat_28, kAccent, 95, 320);

    breakCaption = makeCaption(tile[2], -135, "NEXT BREAK");
    breakTitle = makeLabel(tile[2], &lv_font_montserrat_28, kInk, -60, 340);
    breakWhen = makeLabel(tile[2], &lv_font_montserrat_22, kMuted, 10, 320);
    breakStart = makeButton(tile[2], "Start now", true, 0, 95, 220, onCommandButton, "{\"c\":\"start\"}");

    makeCaption(tile[3], -135, "ACTIONS");
    actBreathe = makeButton(tile[3], "Box breathing", true, 0, -55, 250, onCommandButton, "{\"c\":\"breathe\"}");
    actFocus = makeButton(tile[3], "Focus 60 min", false, 0, 20, 250, onFocusButton, nullptr, &actFocusLabel);
    actStartDay = makeButton(tile[3], "Start day", false, 0, 95, 250, onCommandButton, "{\"c\":\"startDay\"}");
}

void buildPanels(lv_obj_t *screen) {
    waitPanel = makePanel(screen);
    makeCaption(waitPanel, -135, "DAYLINE");
    waitClock = makeLabel(waitPanel, &lv_font_montserrat_48, kInk, -30, 300);
    waitText = makeLabel(waitPanel, &lv_font_montserrat_22, kMuted, 45, 300, "Waiting for Mac");

    duePanel = makePanel(screen);
    dueCaption = makeCaption(duePanel, -160);
    dueTitle = makeLabel(duePanel, &lv_font_montserrat_28, kInk, -100, 320);
    dueDetail = makeLabel(duePanel, &lv_font_montserrat_18, kMuted, -30, 340);
    makeButton(duePanel, "Start", true, 0, 45, 240, onCommandButton, "{\"c\":\"start\"}");
    dueSnooze = makeButton(duePanel, "Snooze", false, -72, 118, 150, onCommandButton, "{\"c\":\"snooze\"}",
                           &dueSnoozeLabel);
    dueSkip = makeButton(duePanel, "Skip", false, 82, 118, 110, onCommandButton, "{\"c\":\"skip\"}");

    sessionPanel = makePanel(screen);
    sessionRing = makeRing(sessionPanel);
    sessionName = makeLabel(sessionPanel, &lv_font_montserrat_22, kMuted, -125, 280);
    sessionTimer = makeLabel(sessionPanel, &lv_font_montserrat_48, kInk, -55, 320);
    sessionState = makeLabel(sessionPanel, &lv_font_montserrat_18, kAccent, -5, 280);
    makeButton(sessionPanel, "Pause", false, -82, 60, 150, onPauseButton, nullptr, &sessionPauseLabel);
    makeButton(sessionPanel, "Done", true, 82, 60, 150, onCommandButton, "{\"c\":\"done\"}");
    makeButton(sessionPanel, "+5 min", false, 0, 132, 140, onCommandButton, "{\"c\":\"extend\"}");

    breathPanel = makePanel(screen);
    for (int i = 0; i <= kPathPoints; i++) {
        float x, y;
        pointOnSquare((double)i / kPathPoints, x, y);
        squarePath[i].x = (lv_coord_t)lroundf(x);
        squarePath[i].y = (lv_coord_t)lroundf(y);
    }
    lv_obj_t *track = lv_line_create(breathPanel);
    lv_line_set_points(track, squarePath, kPathPoints + 1);
    lv_obj_set_style_line_width(track, 2, 0);
    lv_obj_set_style_line_color(track, lv_color_hex(0x48484A), 0);
    breathTrail = lv_line_create(breathPanel);
    lv_obj_set_style_line_width(breathTrail, 6, 0);
    lv_obj_set_style_line_rounded(breathTrail, true, 0);
    lv_obj_set_style_line_color(breathTrail, lv_color_hex(kAccent), 0);
    breathDot = lv_obj_create(breathPanel);
    lv_obj_remove_style_all(breathDot);
    lv_obj_set_size(breathDot, 20, 20);
    lv_obj_set_style_radius(breathDot, 10, 0);
    lv_obj_set_style_bg_opa(breathDot, LV_OPA_COVER, 0);
    lv_obj_set_style_bg_color(breathDot, lv_color_hex(kAccent), 0);
    breathLeft = makeLabel(breathPanel, &lv_font_montserrat_18, kMuted, -195, 200);
    breathPhase = makeLabel(breathPanel, &lv_font_montserrat_28, kInk, -62, 200);
    breathCount = makeLabel(breathPanel, &lv_font_montserrat_48, kAccent, -8, 200);
    lv_obj_t *pause = makeButton(breathPanel, "Pause", false, -66, 150, 122, onPauseButton, nullptr,
                                 &breathPauseLabel);
    lv_obj_t *done = makeButton(breathPanel, "Done", true, 66, 150, 122, onCommandButton, "{\"c\":\"done\"}");
    lv_obj_set_height(pause, 50);
    lv_obj_set_height(done, 50);

    confirmPanel = makePanel(screen);
    makeCaption(confirmPanel, -135, "FINISHED");
    confirmTitle = makeLabel(confirmPanel, &lv_font_montserrat_28, kInk, -65, 320);
    confirmDetail = makeLabel(confirmPanel, &lv_font_montserrat_22, kMuted, 0, 320);
    makeButton(confirmPanel, "Count it", true, -82, 85, 150, onCommandButton, "{\"c\":\"confirm\"}");
    makeButton(confirmPanel, "Discard", false, 82, 85, 150, onCommandButton, "{\"c\":\"discard\"}");
}

void show(Panel next) {
    if (next == shown) return;
    // Back from a break, the first thing to see is the clock, not whichever
    // page was open before it.
    if (next == Panel::Pages) uiShowPage(0);
    shown = next;
    setHidden(waitPanel, next != Panel::Wait);
    setHidden(duePanel, next != Panel::Due);
    setHidden(sessionPanel, next != Panel::Session);
    setHidden(breathPanel, next != Panel::Breath);
    setHidden(confirmPanel, next != Panel::Confirm);
    for (int i = 0; i < 4; i++) setHidden(dots[i], next != Panel::Pages);
}

void updatePages(const Status &s, uint32_t nowMs) {
    char text[96], a[16], b[16];
    int64_t now = s.now(nowMs);

    formatClock(now, s.tz, a, sizeof a);
    setText(nowClock, a);
    const char *caption = "NEXT BREAK";
    const char *title = s.title;
    text[0] = '\0';
    switch (s.mode) {
        case Mode::Off: caption = "TODAY"; break;
        case Mode::NotStarted: caption = "TODAY"; break;
        case Mode::Ended: caption = "TODAY"; break;
        case Mode::Focus:
            caption = "FOCUS";
            title = "Focus";
            if (s.hasFocus) {
                formatClock(s.focusUntil, s.tz, b, sizeof b);
                snprintf(text, sizeof text, "until %s", b);
            }
            break;
        case Mode::Waiting: caption = "WAITING"; title = s.hasBreak ? s.breakName : s.title; break;
        case Mode::Snoozed: caption = "SNOOZED"; title = s.hasBreak ? s.breakName : s.title; break;
        default: break;
    }
    bool counts = s.mode == Mode::Idle || s.mode == Mode::Snoozed || s.mode == Mode::Waiting;
    if (counts && s.hasBreak) {
        int64_t left = s.breakAt - now;
        if (left > 0) {
            formatSpan(left, b, sizeof b);
            snprintf(text, sizeof text, "in %s", b);
        } else {
            snprintf(text, sizeof text, "any moment");
        }
    }
    setText(nowCaption, caption);
    setText(nowTitle, title);
    setText(nowSub, text);
    setHidden(nowSub, s.mode == Mode::NotStarted);
    setHidden(nowStartDay, s.mode != Mode::NotStarted);
    if (s.breaksGoal > 0 && s.mode != Mode::Off) {
        snprintf(text, sizeof text, "%d of %d breaks", s.breaksDone, s.breaksGoal);
        setRing(nowRing, s.breaksDone * 1000 / s.breaksGoal);
    } else {
        text[0] = '\0';
        setRing(nowRing, 0);
    }
    setText(nowFooter, text);

    if (s.hasMeeting && s.meetingEnd > now) {
        bool running = s.meetingStart <= now;
        setText(meetCaption, running ? "IN A MEETING" : "NEXT MEETING");
        setText(meetTitle, s.meetingName);
        formatClock(s.meetingStart, s.tz, a, sizeof a);
        formatClock(s.meetingEnd, s.tz, b, sizeof b);
        snprintf(text, sizeof text, "%s - %s", a, b);
        setText(meetTime, text);
        formatSpan(running ? s.meetingEnd - now : s.meetingStart - now, b, sizeof b);
        snprintf(text, sizeof text, running ? "ends in %s" : "in %s", b);
        setText(meetCountdown, text);
    } else {
        setText(meetCaption, "MEETINGS");
        setText(meetTitle, s.mode == Mode::Off ? "Day off" : "No more meetings today");
        setText(meetTime, "");
        setText(meetCountdown, "");
    }

    if (s.hasBreak) {
        setText(breakTitle, s.breakName);
        formatClock(s.breakAt, s.tz, a, sizeof a);
        int64_t left = s.breakAt - now;
        if (left > 0) {
            formatSpan(left, b, sizeof b);
            snprintf(text, sizeof text, "at %s, in %s", a, b);
        } else {
            snprintf(text, sizeof text, "at %s", a);
        }
        setText(breakWhen, text);
    } else {
        setText(breakTitle, "No break planned");
        setText(breakWhen, "");
    }
    setHidden(breakStart, !s.hasBreak);

    setText(actFocusLabel, s.hasFocus ? "End focus" : "Focus 60 min");
    bool dayRunning = s.mode != Mode::Off && s.mode != Mode::NotStarted && s.mode != Mode::Ended;
    setHidden(actStartDay, s.mode != Mode::NotStarted);
    setHidden(actBreathe, !dayRunning);
    setHidden(actFocus, !dayRunning);
}

void updateDue(const Status &s) {
    setText(dueCaption, s.overdue ? "OVERDUE" : "BREAK DUE");
    setColor(dueCaption, s.overdue ? kAlert : kAccent);
    setText(dueTitle, s.title[0] ? s.title : "Movement break");
    setText(dueDetail, s.detail);
    char text[24];
    snprintf(text, sizeof text, "Snooze (%d)", s.snoozesLeft);
    setText(dueSnoozeLabel, text);
    bool canSnooze = s.snoozesLeft > 0;
    setHidden(dueSnooze, !canSnooze);
    lv_obj_align(dueSkip, LV_ALIGN_CENTER, canSnooze ? 82 : 0, 118);
}

void updateSession(const Status &s, uint32_t nowMs) {
    char text[24];
    int left = s.remaining(nowMs);
    setText(sessionName, s.sessionName);
    formatTimer(left, text, sizeof text);
    setText(sessionTimer, text);
    setText(sessionState, s.sessionPaused ? "Paused" : (left == 0 ? "Time is up" : ""));
    setText(sessionPauseLabel, s.sessionPaused ? "Resume" : "Pause");
    setRing(sessionRing, (int)((int64_t)(s.sessionLength - left) * 1000 / s.sessionLength));
}

void updateBreath(const Status &s, uint32_t nowMs) {
    static const char *const names[4] = {"Breathe in", "Hold", "Breathe out", "Hold"};
    char text[24];
    BreathMoment moment = breathMoment(s.breathElapsed(nowMs), s.breath);
    setText(breathPhase, s.sessionPaused ? "Paused" : names[moment.phase]);
    snprintf(text, sizeof text, "%d", moment.secondsLeft);
    setText(breathCount, text);
    formatTimer(s.remaining(nowMs), text, sizeof text);
    setText(breathLeft, text);
    setText(breathPauseLabel, s.sessionPaused ? "Resume" : "Pause");

    float x, y;
    pointOnSquare(moment.progress, x, y);
    int whole = (int)(moment.progress * kPathPoints);
    if (whole > kPathPoints) whole = kPathPoints;
    memcpy(trailPath, squarePath, sizeof(lv_point_t) * (whole + 1));
    trailPath[whole + 1].x = (lv_coord_t)lroundf(x);
    trailPath[whole + 1].y = (lv_coord_t)lroundf(y);
    lv_line_set_points(breathTrail, trailPath, whole + 2);
    lv_obj_set_pos(breathDot, (lv_coord_t)lroundf(x) - 10, (lv_coord_t)lroundf(y) - 10);
}

}  // namespace

void uiInit(CommandSender sender) {
    sendCommand = sender;
    lv_obj_t *screen = lv_scr_act();
    lv_obj_set_style_bg_color(screen, lv_color_black(), 0);
    lv_obj_clear_flag(screen, LV_OBJ_FLAG_SCROLLABLE);
    buildPages(screen);
    buildPanels(screen);
    show(Panel::Wait);
}

void uiShowPage(int index) {
    if (index < 0 || index > 3) return;
    lv_obj_set_tile(tiles, tile[index], LV_ANIM_OFF);
    onTileChanged(nullptr);
}

bool uiWantsAttention() { return attention; }
bool uiIsBusy() { return busy; }

void uiUpdate(const Status &status, bool connected, uint32_t nowMs) {
    current = status;
    bool live = connected && status.valid && status.age(nowMs) < kStaleSeconds;
    attention = false;
    busy = false;
    if (!live) {
        show(Panel::Wait);
        char clock[16] = "";
        // The last clock the Mac sent keeps running, so the display is
        // still a clock while the Mac sleeps.
        if (status.valid) formatClock(status.now(nowMs), status.tz, clock, sizeof clock);
        setText(waitClock, clock);
        setText(waitText, connected ? "Mac is quiet" : "Waiting for Mac");
        return;
    }
    switch (status.mode) {
        case Mode::Confirm:
            show(Panel::Confirm);
            attention = true;
            setText(confirmTitle, status.title);
            setText(confirmDetail, status.detail);
            break;
        case Mode::Session:
            busy = true;
            if (status.hasSession && status.sessionIsBreathing) {
                show(Panel::Breath);
                updateBreath(status, nowMs);
            } else {
                show(Panel::Session);
                updateSession(status, nowMs);
            }
            break;
        case Mode::Due:
            show(Panel::Due);
            attention = true;
            updateDue(status);
            break;
        default:
            show(Panel::Pages);
            updatePages(status, nowMs);
            break;
    }
}

}  // namespace dayline
