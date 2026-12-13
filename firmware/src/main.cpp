// Dayline desk display. Shows what the Mac app says is next and sends taps
// back, over Bluetooth LE. The Mac side is Sources/Dayline/DeviceBridge.swift
// and the wire format is Sources/DaylineCore/DeviceLink.swift.
//
// Display, touch and LVGL setup follow Waveshare's own example for this
// board (05_LVGL_Widgets), which is the configuration known to work on it.

#include <Arduino.h>
#include <Arduino_GFX_Library.h>
#include <NimBLEDevice.h>
#include <TouchDrvCSTXXX.hpp>
#include <Wire.h>
#include <lvgl.h>

#include <string>

#include "model.h"
#include "pins.h"
#include "ui.h"

// Must match DeviceLink in the Mac app.
static const char *kServiceUUID = "D4711E00-5A1E-4D0E-9E2B-DA71E0000001";
static const char *kStatusUUID = "D4711E00-5A1E-4D0E-9E2B-DA71E0000002";
static const char *kCommandUUID = "D4711E00-5A1E-4D0E-9E2B-DA71E0000003";
static const size_t kLineLimit = 1024;

static const uint8_t kBright = 220;
static const uint8_t kDim = 60;
static const uint8_t kResting = 25;
static const uint32_t kDimAfterMs = 30000;

extern "C" uint32_t dayline_millis(void) { return millis(); }

static Arduino_DataBus *bus =
    new Arduino_ESP32QSPI(LCD_CS, LCD_SCLK, LCD_SDIO0, LCD_SDIO1, LCD_SDIO2, LCD_SDIO3);
static Arduino_CO5300 *gfx = new Arduino_CO5300(bus, LCD_RESET, 0, LCD_WIDTH, LCD_HEIGHT, 6, 0, 0, 0);

static TouchDrvCST92xx touch;
static bool touchOnline = false;
static volatile bool touchEvent = false;
static uint32_t lastTouchEventMs = 0;
static uint32_t lastTouchMs = 0;

static lv_disp_draw_buf_t drawBuffer;
static lv_disp_drv_t displayDriver;
static lv_indev_drv_t inputDriver;

static NimBLECharacteristic *commandCharacteristic = nullptr;
static volatile bool linkUp = false;
static volatile bool sayHello = false;
static SemaphoreHandle_t inboxLock;
static std::string inbox;    // bytes from the Mac, filled on the Bluetooth task
static std::string partial;  // the line being assembled, on the main loop
static bool discarding = false;

static dayline::Status status;
static uint8_t brightness = 0;

// MARK: Display

// The panel wants even-sized, even-aligned areas.
static void roundArea(lv_disp_drv_t *, lv_area_t *area) {
    if (area->x1 % 2 != 0) area->x1--;
    if (area->y1 % 2 != 0) area->y1--;
    if (area->x2 % 2 == 0) area->x2++;
    if (area->y2 % 2 == 0) area->y2++;
}

static void flushArea(lv_disp_drv_t *driver, const lv_area_t *area, lv_color_t *pixels) {
    uint32_t width = area->x2 - area->x1 + 1;
    uint32_t height = area->y2 - area->y1 + 1;
    gfx->draw16bitRGBBitmap(area->x1, area->y1, (uint16_t *)&pixels->full, width, height);
    lv_disp_flush_ready(driver);
}

static void setBrightness(uint8_t level) {
    if (level == brightness) return;
    brightness = level;
    gfx->setBrightness(level);
}

// MARK: Touch

static void readTouch(lv_indev_drv_t *, lv_indev_data_t *data) {
    static int16_t x[5], y[5];
    static bool pressed = false;
    static lv_point_t last = {0, 0};
    uint32_t now = millis();
    if (touchOnline && touchEvent) {
        touchEvent = false;
        lastTouchEventMs = now;
        uint8_t points = touch.getPoint(x, y, touch.getSupportTouchPoint());
        if (points > 0) {
            pressed = true;
            last.x = x[0];
            last.y = y[0];
            lastTouchMs = now;
        } else {
            pressed = false;
        }
    } else if (pressed && now - lastTouchEventMs > 200) {
        // The controller reports continuously while a finger is down. If it
        // went quiet without a release, do not leave a button held.
        pressed = false;
    }
    data->point = last;
    data->state = pressed ? LV_INDEV_STATE_PR : LV_INDEV_STATE_REL;
}

static void beginTouch() {
    pinMode(TP_RST, OUTPUT);
    digitalWrite(TP_RST, LOW);
    delay(30);
    digitalWrite(TP_RST, HIGH);
    delay(50);
    touch.setPins(TP_RST, TP_INT);
    touchOnline = touch.begin(Wire, TP_ADDRESS, IIC_SDA, IIC_SCL);
    if (!touchOnline) {
        // Still useful as a display; say so on the serial log and carry on.
        Serial.println("touch controller not found");
        return;
    }
    touch.setMaxCoordinates(LCD_WIDTH, LCD_HEIGHT);
    touch.setMirrorXY(true, true);
    attachInterrupt(TP_INT, []() { touchEvent = true; }, FALLING);
}

// MARK: Bluetooth

static void sendCommand(const char *json) {
    if (!linkUp || !commandCharacteristic) return;
    std::string line(json);
    line.push_back('\n');
    commandCharacteristic->setValue(line);
    commandCharacteristic->notify();
}

class ServerEvents : public NimBLEServerCallbacks {
    void onConnect(NimBLEServer *, NimBLEConnInfo &) override { linkUp = true; }
    void onDisconnect(NimBLEServer *, NimBLEConnInfo &, int) override {
        linkUp = false;
        NimBLEDevice::startAdvertising();
    }
};

class StatusEvents : public NimBLECharacteristicCallbacks {
    void onWrite(NimBLECharacteristic *characteristic, NimBLEConnInfo &) override {
        NimBLEAttValue value = characteristic->getValue();
        xSemaphoreTake(inboxLock, portMAX_DELAY);
        // A stalled main loop must not let this grow without end.
        if (inbox.size() < 4 * kLineLimit) inbox.append((const char *)value.data(), value.length());
        xSemaphoreGive(inboxLock);
    }
};

class CommandEvents : public NimBLECharacteristicCallbacks {
    void onSubscribe(NimBLECharacteristic *, NimBLEConnInfo &, uint16_t subValue) override {
        // The Mac is listening: ask for a status straight away.
        if (subValue != 0) sayHello = true;
    }
};

static void beginBluetooth() {
    NimBLEDevice::init("Dayline");
    NimBLEDevice::setMTU(247);
    NimBLEServer *server = NimBLEDevice::createServer();
    server->setCallbacks(new ServerEvents());
    NimBLEService *service = server->createService(kServiceUUID);
    NimBLECharacteristic *statusCharacteristic =
        service->createCharacteristic(kStatusUUID, NIMBLE_PROPERTY::WRITE);
    statusCharacteristic->setCallbacks(new StatusEvents());
    commandCharacteristic = service->createCharacteristic(kCommandUUID, NIMBLE_PROPERTY::NOTIFY);
    commandCharacteristic->setCallbacks(new CommandEvents());
    server->start();

    NimBLEAdvertising *advertising = NimBLEDevice::getAdvertising();
    advertising->addServiceUUID(kServiceUUID);
    advertising->setName("Dayline");
    advertising->enableScanResponse(true);
    advertising->start();
}

// Splits what arrived into lines and applies each status.
static void drainInbox() {
    std::string bytes;
    xSemaphoreTake(inboxLock, portMAX_DELAY);
    bytes.swap(inbox);
    xSemaphoreGive(inboxLock);
    for (char byte : bytes) {
        if (byte == '\n') {
            if (!discarding && !partial.empty()) {
                dayline::parseStatus(partial.data(), partial.size(), millis(), status);
            }
            partial.clear();
            discarding = false;
        } else if (!discarding) {
            partial.push_back(byte);
            if (partial.size() > kLineLimit) {
                partial.clear();
                discarding = true;
            }
        }
    }
}

// MARK: Arduino

void setup() {
    Serial.begin(115200);
    inboxLock = xSemaphoreCreateMutex();
    Wire.begin(IIC_SDA, IIC_SCL);
    beginTouch();

    gfx->begin();
    gfx->fillScreen(0x0000);
    setBrightness(kBright);

    lv_init();
    // One eighth of the screen, in internal memory the display bus can send
    // from directly. Bluetooth needs most of the rest.
    size_t pixels = LCD_WIDTH * LCD_HEIGHT / 8;
    lv_color_t *buffer = (lv_color_t *)heap_caps_malloc(pixels * sizeof(lv_color_t), MALLOC_CAP_DMA);
    if (!buffer) buffer = (lv_color_t *)malloc(pixels * sizeof(lv_color_t));
    lv_disp_draw_buf_init(&drawBuffer, buffer, nullptr, pixels);
    lv_disp_drv_init(&displayDriver);
    displayDriver.hor_res = LCD_WIDTH;
    displayDriver.ver_res = LCD_HEIGHT;
    displayDriver.flush_cb = flushArea;
    displayDriver.rounder_cb = roundArea;
    displayDriver.draw_buf = &drawBuffer;
    lv_disp_drv_register(&displayDriver);
    lv_indev_drv_init(&inputDriver);
    inputDriver.type = LV_INDEV_TYPE_POINTER;
    inputDriver.read_cb = readTouch;
    lv_indev_drv_register(&inputDriver);

    dayline::uiInit(sendCommand);
    beginBluetooth();
    lastTouchMs = millis();
    Serial.println("Dayline display ready");
}

void loop() {
    static uint32_t lastFrameMs = 0;
    static bool hadAttention = false;
    uint32_t now = millis();

    drainInbox();
    if (sayHello) {
        sayHello = false;
        sendCommand("{\"c\":\"hello\"}");
    }
    if (!linkUp && !partial.empty()) {
        partial.clear();
        discarding = false;
    }

    if (now - lastFrameMs >= 33) {
        lastFrameMs = now;
        dayline::uiUpdate(status, linkUp, now);
        bool attention = dayline::uiWantsAttention();
        // A break coming due lights the screen, like a touch does.
        if (attention && !hadAttention) lastTouchMs = now;
        hadAttention = attention;
        bool awake = now - lastTouchMs < kDimAfterMs;
        if (awake || attention || dayline::uiIsBusy()) {
            setBrightness(kBright);
        } else {
            setBrightness(linkUp ? kDim : kResting);
        }
    }

    lv_timer_handler();
    delay(5);
}
