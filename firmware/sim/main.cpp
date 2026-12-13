// Renders the display's screens on a desk machine, one PPM image each, so a
// layout change can be looked at without flashing. See sim/render.sh.
//
// It runs the same ui.cpp and model.cpp as the firmware against a fake clock
// and a framebuffer, and feeds them status lines in the Mac's wire format.

#include <lvgl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <string>

#include "../src/model.h"
#include "../src/ui.h"

static const int kSize = 466;
static uint32_t fakeMs = 1000;
static lv_color_t frame[kSize * kSize];
static std::string lastCommand;

extern "C" uint32_t dayline_millis(void) { return fakeMs; }

static void flush(lv_disp_drv_t *driver, const lv_area_t *area, lv_color_t *pixels) {
    for (int y = area->y1; y <= area->y2; y++) {
        for (int x = area->x1; x <= area->x2; x++) frame[y * kSize + x] = *pixels++;
    }
    lv_disp_flush_ready(driver);
}

static bool touchDown = false;
static lv_point_t touchAt = {0, 0};
static void readTouch(lv_indev_drv_t *, lv_indev_data_t *data) {
    data->point = touchAt;
    data->state = touchDown ? LV_INDEV_STATE_PR : LV_INDEV_STATE_REL;
}

static void run(const dayline::Status &status, bool connected, int ms) {
    for (int t = 0; t < ms; t += 16) {
        fakeMs += 16;
        dayline::uiUpdate(status, connected, fakeMs);
        lv_timer_handler();
    }
}

// The glass is round: everything outside the circle is drawn as a grey mat.
static void save(const char *directory, const char *name) {
    char path[512];
    snprintf(path, sizeof path, "%s/%s.ppm", directory, name);
    FILE *file = fopen(path, "wb");
    if (!file) {
        perror(path);
        exit(1);
    }
    fprintf(file, "P6\n%d %d\n255\n", kSize, kSize);
    for (int y = 0; y < kSize; y++) {
        for (int x = 0; x < kSize; x++) {
            double dx = x - 232.5, dy = y - 232.5;
            unsigned char rgb[3] = {58, 58, 60};
            if (dx * dx + dy * dy <= 233.0 * 233.0) {
                lv_color_t c = frame[y * kSize + x];
                rgb[0] = (unsigned char)(c.ch.red * 255 / 31);
                rgb[1] = (unsigned char)(c.ch.green * 255 / 63);
                rgb[2] = (unsigned char)(c.ch.blue * 255 / 31);
            }
            fwrite(rgb, 1, 3, file);
        }
    }
    fclose(file);
}

static dayline::Status parse(const char *json) {
    dayline::Status status;
    if (!dayline::parseStatus(json, strlen(json), fakeMs, status)) {
        fprintf(stderr, "status did not parse: %s\n", json);
        exit(1);
    }
    return status;
}

static void tap(const dayline::Status &status, int x, int y) {
    touchAt.x = (lv_coord_t)x;
    touchAt.y = (lv_coord_t)y;
    touchDown = true;
    run(status, true, 120);
    touchDown = false;
    run(status, true, 120);
}

static int failures = 0;
static void expectCommand(const char *what, const char *json) {
    if (lastCommand != json) {
        fprintf(stderr, "FAIL %s: expected %s, got %s\n", what, json, lastCommand.c_str());
        failures++;
    }
    lastCommand.clear();
}

int main(int argc, char **argv) {
    const char *out = argc > 1 ? argv[1] : ".";
    lv_init();
    static lv_disp_draw_buf_t buffer;
    static lv_color_t pixels[kSize * 60];
    lv_disp_draw_buf_init(&buffer, pixels, nullptr, kSize * 60);
    static lv_disp_drv_t display;
    lv_disp_drv_init(&display);
    display.hor_res = kSize;
    display.ver_res = kSize;
    display.flush_cb = flush;
    display.draw_buf = &buffer;
    lv_disp_drv_register(&display);
    static lv_indev_drv_t input;
    lv_indev_drv_init(&input);
    input.type = LV_INDEV_TYPE_POINTER;
    input.read_cb = readTouch;
    lv_indev_drv_register(&input);

    dayline::uiInit([](const char *json) { lastCommand = json; });

    // 2026-12-14 10:48 in Prague (UTC+1).
    const long long t = 1797241680;
    char json[1024];
    dayline::Status status;

    run(status, false, 200);
    save(out, "01-waiting");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"idle\",\"ti\":\"Box breathing\",\"de\":\"\",\"od\":0,"
             "\"sn\":2,\"bd\":3,\"bg\":6,\"bk\":{\"at\":%lld,\"n\":\"Box breathing\",\"br\":1},"
             "\"mt\":{\"s\":%lld,\"e\":%lld,\"n\":\"Tydenni sync - Penezenka a portfolio\"}}",
             t, t + 12 * 60, t + 42 * 60, t + 72 * 60);
    status = parse(json);
    run(status, true, 200);
    save(out, "02-now");
    dayline::uiShowPage(1);
    run(status, true, 200);
    save(out, "03-next-meeting");
    dayline::uiShowPage(2);
    run(status, true, 200);
    save(out, "04-next-break");
    tap(status, 233, 328);
    expectCommand("Start now", "{\"c\":\"start\"}");
    dayline::uiShowPage(3);
    run(status, true, 200);
    save(out, "05-actions");
    tap(status, 233, 178);
    expectCommand("Box breathing", "{\"c\":\"breathe\"}");
    tap(status, 233, 253);
    expectCommand("Focus", "{\"c\":\"focus\",\"min\":60}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"idle\",\"ti\":\"Stand-up stretch\",\"de\":\"\",\"od\":0,"
             "\"sn\":2,\"bd\":3,\"bg\":6,\"bk\":{\"at\":%lld,\"n\":\"Stand-up stretch\",\"br\":0},"
             "\"mt\":{\"s\":%lld,\"e\":%lld,\"n\":\"Roadmap review\"}}",
             t, t + 40 * 60, t - 18 * 60, t + 12 * 60);
    status = parse(json);
    dayline::uiShowPage(1);
    run(status, true, 200);
    save(out, "06-in-a-meeting");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"due\",\"ti\":\"Stand-up stretch\","
             "\"de\":\"Seated 52 min. Free until 11:30.\",\"od\":0,\"sn\":2,\"bd\":3,\"bg\":6,"
             "\"bk\":{\"at\":%lld,\"n\":\"Stand-up stretch\",\"br\":0}}",
             t, t);
    status = parse(json);
    run(status, true, 200);
    save(out, "07-break-due");
    tap(status, 233, 278);
    expectCommand("Start", "{\"c\":\"start\"}");
    tap(status, 161, 351);
    expectCommand("Snooze", "{\"c\":\"snooze\"}");
    tap(status, 315, 351);
    expectCommand("Skip", "{\"c\":\"skip\"}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"session\",\"ti\":\"Box breathing\",\"de\":\"\",\"od\":0,"
             "\"sn\":2,\"bd\":3,\"bg\":6,\"se\":{\"n\":\"Box breathing\",\"len\":180,\"rem\":134,\"el\":46,"
             "\"p\":0,\"br\":[4,4,4,4]}}",
             t);
    status = parse(json);
    run(status, true, 200);   // 46 s in: the second hold, up the left side
    save(out, "08-breathing-hold");
    run(status, true, 5000);  // 51 s in: breathing in again, along the top
    save(out, "09-breathing-in");
    tap(status, 299, 383);
    expectCommand("Done (breathing)", "{\"c\":\"done\"}");
    tap(status, 167, 383);
    expectCommand("Pause (breathing)", "{\"c\":\"pause\"}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"session\",\"ti\":\"Standing block\",\"de\":\"\",\"od\":0,"
             "\"sn\":2,\"bd\":3,\"bg\":6,\"se\":{\"n\":\"Standing block\",\"len\":1800,\"rem\":1124,\"el\":676,"
             "\"p\":0}}",
             t);
    status = parse(json);
    run(status, true, 200);
    save(out, "10-session");
    tap(status, 151, 293);
    expectCommand("Pause", "{\"c\":\"pause\"}");
    tap(status, 315, 293);
    expectCommand("Done", "{\"c\":\"done\"}");
    tap(status, 233, 365);
    expectCommand("+5 min", "{\"c\":\"extend\"}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"session\",\"ti\":\"Standing block\",\"de\":\"\",\"od\":0,"
             "\"sn\":2,\"bd\":3,\"bg\":6,\"se\":{\"n\":\"Standing block\",\"len\":1800,\"rem\":1124,\"el\":676,"
             "\"p\":1}}",
             t);
    status = parse(json);
    run(status, true, 200);
    save(out, "11-session-paused");
    tap(status, 151, 293);
    expectCommand("Resume", "{\"c\":\"resume\"}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"confirm\",\"ti\":\"Standing block\","
             "\"de\":\"30 min. Count it?\",\"od\":0,\"sn\":2,\"bd\":3,\"bg\":6}",
             t);
    status = parse(json);
    run(status, true, 200);
    save(out, "12-confirm");
    tap(status, 151, 318);
    expectCommand("Count it", "{\"c\":\"confirm\"}");
    tap(status, 315, 318);
    expectCommand("Discard", "{\"c\":\"discard\"}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"focus\",\"ti\":\"Focus\",\"de\":\"\",\"od\":0,"
             "\"sn\":2,\"bd\":4,\"bg\":6,\"fo\":%lld,\"bk\":{\"at\":%lld,\"n\":\"Squats\",\"br\":0}}",
             t, t + 45 * 60, t + 20 * 60);
    status = parse(json);
    run(status, true, 200);
    save(out, "13-focus");
    dayline::uiShowPage(3);
    run(status, true, 200);
    tap(status, 233, 253);
    expectCommand("End focus", "{\"c\":\"focusOff\"}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"notStarted\",\"ti\":\"Day not started\",\"de\":\"\","
             "\"od\":0,\"sn\":3,\"bd\":0,\"bg\":6}",
             t - 2 * 3600);
    status = parse(json);
    dayline::uiShowPage(0);
    run(status, true, 200);
    save(out, "14-not-started");
    tap(status, 233, 313);
    expectCommand("Start day", "{\"c\":\"startDay\"}");

    snprintf(json, sizeof json,
             "{\"v\":1,\"t\":%lld,\"tz\":3600,\"m\":\"due\",\"ti\":\"Walking-pad session with a long name\","
             "\"de\":\"Mat mobility is behind, 0 of 1 today. Free until 15:00.\",\"od\":1,\"sn\":0,"
             "\"bd\":3,\"bg\":6}",
             t);
    status = parse(json);
    run(status, true, 200);
    save(out, "15-overdue-no-snooze");

    // The Mac went quiet: the link is up but nothing has arrived for a while.
    run(status, true, 80000);
    save(out, "16-mac-quiet");

    if (failures) return 1;
    printf("rendered 16 screens, every button sent its command\n");
    return 0;
}
