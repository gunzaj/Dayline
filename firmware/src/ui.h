// The screens. Plain LVGL, no hardware, so sim/ can render them on a desk
// machine and the firmware shows the same thing.
#pragma once

#include <stdint.h>

#include "model.h"

namespace dayline {

// Sends one command line to the Mac, e.g. {"c":"start"}.
typedef void (*CommandSender)(const char *json);

void uiInit(CommandSender sender);
// Call a few dozen times a second. `connected` is the Bluetooth link.
void uiUpdate(const Status &status, bool connected, uint32_t nowMs);
// True while something wants an answer: a due break or a finished timer.
bool uiWantsAttention();
// True while a session is on screen, so the display stays bright.
bool uiIsBusy();
// Jumps to one of the four swipe pages (0 Now, 1 Meeting, 2 Break, 3 Actions).
void uiShowPage(int index);

}  // namespace dayline
