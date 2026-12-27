# Desk display

An optional round touch screen that sits next to the keyboard. It shows what
Dayline's status card shows, and its buttons do what the card's buttons do.

![The display's screens](images/device-screens.png)

Hardware: a Waveshare **ESP32-S3-Touch-AMOLED-1.75C** (466 × 466 round AMOLED,
touch, Bluetooth). Nothing else is supported.

## What it shows

Swipe left and right between four pages:

| Page | Shows | Buttons |
| --- | --- | --- |
| Now | The time, the next break and how long until it, today's breaks as a ring | Start day, before the day has started |
| Next meeting | The meeting running now or the next one today, its times and a countdown | |
| Next break | Which break is next and when | Start now |
| Actions | | Box breathing, Focus 60 min or End focus |

Some things take over the screen by themselves and hand it back when done:

- **A break is due.** The one suggestion, with Start and Not now. Not now
  skips this break; the next one is a full interval away.
- **A session is running.** The time left on a ring, with Pause, Done and
  +5 min.
- **Box breathing.** The same square as on the Mac, in step with it: the dot
  runs along the top to breathe in, down the right to hold, along the bottom
  to breathe out and up the left to hold.
- **A question is waiting.** Count it or Discard, for a call or for a session
  that ended while Dayline was not running. Other sessions count by themselves.

The screen dims after 30 seconds without a touch. It stays bright during a
session and lights up when a break comes due.

When the Mac sleeps or is out of range, the display keeps showing the time
and says it is waiting. It reconnects by itself.

## Set it up

1. Plug the display into the Mac with a USB-C cable that carries data.
2. In the repository, run:

   ```sh
   make device
   ```

   The first run downloads the ESP32 build tools (about 1 GB, several
   minutes). The display restarts and shows "Waiting for Mac".
3. In Dayline, open **Settings › Desk Display** and switch on **Use a desk
   display**. macOS asks once whether Dayline may use Bluetooth.
4. The status changes to "Connected to Dayline" within a few seconds.

After that the display only needs power. Any USB charger works, and so does
its battery. It does not need to stay plugged into the Mac.

If flashing fails, hold the BOOT button, press and release RESET, release
BOOT, and run `make device` again.

To go back to Waveshare's own software, flash the factory image from
<https://github.com/waveshareteam/ESP32-S3-Touch-AMOLED-1.75C>.

## Privacy

Dayline is local-first, and the display is the one place where data leaves
the Mac without the AI switch. So it is off by default, and:

- The display receives the time, the next break, the current or next meeting
  (title and times), the running session and today's break count. Nothing
  else: no journal, no mood, no health data, no other meetings.
- The link is Bluetooth LE without encryption. Someone within a few metres
  with a radio sniffer could read it. **Show meeting titles** in Settings
  replaces every title with "Meeting".
- Dayline remembers the first display it connects to and never talks to
  another. **Forget This Display** lets it pick up a new one.
- The display can start, snooze, skip, pause, extend, end and confirm a break,
  start box breathing, start and end focus, and start the day. It cannot read
  anything back, change settings, or delete or export data.
- The firmware has no Wi-Fi code and never connects to the internet.

## Limits

- Text is plain ASCII. Accents are folded ("Týdenní" shows as "Tydenni") and
  emoji are dropped.
- One display per Mac.
- Skip from the display records the reason as "Busy".
- The battery level is not shown.

## How it works

The Mac is the Bluetooth central and the display the peripheral. The display
advertises one service; Dayline writes status lines to one characteristic and
gets command lines as notifications on another. Both are JSON, one object per
line.

| Piece | Where |
| --- | --- |
| Wire format, text folding, command parsing | `Sources/DaylineCore/DeviceLink.swift` (covered by `dayline-checks`) |
| Bluetooth link and the model glue | `Sources/Dayline/DeviceBridge.swift` |
| Settings pane | `Sources/Dayline/Views/SettingsDeviceTab.swift` |
| Firmware: screens | `firmware/src/ui.cpp` |
| Firmware: status parsing, clock, breathing maths | `firmware/src/model.cpp` |
| Firmware: display, touch, Bluetooth | `firmware/src/main.cpp` |
| Simulator | `firmware/sim/` |

A status is sent when it changes and at least every 20 seconds. It carries the
Mac's clock, so the display needs no clock of its own, and counts down between
updates by itself. A status looks like this:

```json
{"v":1,"t":1797241680,"tz":3600,"m":"idle","ti":"Box breathing","de":"",
 "od":0,"sn":2,"bd":3,"bg":6,
 "bk":{"at":1797242400,"n":"Box breathing","br":1},
 "mt":{"s":1797244200,"e":1797246000,"n":"Weekly sync"}}
```

A command is `{"c":"start"}`. The full list is in `DeviceCommand`.

### Changing the screens

```sh
make device-screens
```

renders every screen to `firmware/sim/out` as PNG, on the Mac, without the
hardware, and checks that each button sends its command. It needs
`pip3 install pillow` and one earlier `make device` (or
`./scripts/flash-device.sh --build`) for the libraries. CI runs the same
thing and keeps the images and the firmware binary as the `Dayline-display`
artifact.
