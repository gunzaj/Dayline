# Changelog

## 1.3.0 — 2026-12-27

### It notices when you leave

- Being away from the Mac restarts the sitting timer: 5 minutes locked or
  asleep, or 10 minutes without touching it.
- Back at the desk, a card asks whether the time counts. Around midday it asks
  whether it was lunch. "I Was Here" puts the timer back if you were reading.
- No break is prompted while you are away.

### One suggestion

- A due break shows one thing to do, not three. Something Else shows the next
  best. The score and its parts are behind Why This.
- Snooze and Not Now are one button: Later while you have snoozes left, then
  Skip This Break. Skipping no longer marks the hour as busy, and the next
  break is a full interval away.

### Sessions count by themselves

- A session you started counts when it ends. A card stays for half an hour
  where you can change the amount or undo it.
- Calls, time away and sessions that ended while Dayline was closed still ask.

### Hands-free breaks

- Steps, sets, reps and rests run by themselves. A voice says each step,
  counts the reps and calls the rests.
- Guided sessions fill the main screen, large enough to read from the mat.
  Space pauses, the right arrow skips ahead, M mutes the voice and Esc goes
  back to the window. Both are off during calls, and each has a switch in
  Settings › General.

### Fixed

- The Breathing Sound switch had no effect.
- A set of reps finished in under a minute counted for nothing.
- Generic sets said "per hand".

## 1.2.4 — 2026-12-22

### A desk display

- Dayline can drive a small round touch screen on the desk: a Waveshare
  ESP32-S3-Touch-AMOLED-1.75C running the firmware in `firmware/`.
- Four pages to swipe between: the time and next break, the current or next
  meeting, the next break with Start Now, and actions (box breathing, focus).
- A due break, a running session, box breathing and a finished timer take over
  the screen with their own buttons. A due break shows the menu's best card,
  with Start and Not Now. The breathing square runs in step with the one on
  the Mac.
- It connects over Bluetooth and reconnects by itself. Off by default, under
  Settings › Desk Display; Bluetooth is not used until it is switched on.
- Meeting titles can be replaced with "Meeting". The display gets no journal,
  mood or health data.
- `make device` builds and flashes the firmware. `make device-screens` renders
  every screen without the hardware.
- Not yet tried on the hardware: the firmware compiles and its screens are
  checked in a simulator, but the first flash is still to come.

### Activities you set up once

- Settings › Activities is one list of what you want to do. It replaces the
  Activity Targets card, the per-exercise settings and the activity half of
  Equipment. Your targets and settings move over by themselves.
- An activity is a session and how often: 3 × 10 reps three times a day, or
  10 minutes twice a week. Switched off, it can still be started by hand but
  is never suggested.
- A session comes due as the day or week passes, so a once-a-day activity no
  longer takes the first break of the morning. Daily targets start fresh each
  morning. A weekly shortfall carries to the end of the week.
- A break offers the three activities that fit the moment best, the first
  marked Best fit. Each card gives two short reasons and its score as one
  bar. Not Now asks again in 15 minutes. Show Three More pages on.
- The amount you did is logged. 20 of 30 reps counts as part of a session,
  and more than planned counts up to one and a half.
- 1:1s and small calls count as camera on, so only activities set for any
  call come up in them. Camera Off in This Meeting changes that per meeting.
- Today's plan forecasts the rest of the day with the same scores and names
  what will fall short.
- Pins, Keep This Pick and the fixed exercise rotation are gone. The pick
  happens at the break.

### A coach for today

- Coach (⌘3) is a conversation about today with the AI provider set up in
  Settings › AI. It sees what the break planner sees: today's breaks, the
  free times, the latest check-in and insight.
- It asks back with answers you tap, and keeps a What Matters Today list that
  the break planner also reads.
- It can offer to add, move, skip or restore a break, or to start a focus
  block or an activity. Nothing changes until you tap Apply.
- One conversation a day, kept for two weeks. It works with Anthropic, OpenAI
  and custom endpoints. `dayline://open/coach` opens it.
- The sections of the window are now ⌘1 to ⌘7, in sidebar order.

### Every call is a chance to move

- Each call now gets the walking pad or the standing desk, not only the ones a
  rule matches. A 1:1 or a small call defaults to walking, a large meeting to
  standing. Exclude rules still win.
- Dayline learns from what you do. A walk or standing block that ran during a
  meeting, a choice you made in the plan, or "Not this one" decides that
  meeting next time. After three meetings of the same size, new ones of that
  size follow too.
- A meeting's menu has Always for This Meeting: Always Walk, Always Stand or
  Always Sit. It holds until you change it.
- Each call in the plan says why it got its suggestion, such as "What you
  usually do here, 4 times".
- A call you picked for walking or standing, today or with Always, that ends
  with nothing logged asks "Did you walk during …?". Log It counts the call's
  minutes, which you can change first. Don't Count records nothing and treats
  the call as taken sitting. Picking what Dayline already suggested now counts
  as your pick.
- The AI plan is told which calls you will take on your feet.
- Settings › Calendar › Suggest moving in every call turns this off.

### More control over today's plan

- Each break's menu in the plan, and the right-click menu, now has Start Now,
  Move To and Skip This Break.
- Add Break, next to The Day, puts a break into today's plan at a quarter
  hour you choose. It comes due at that time, can be moved like any other,
  and Remove This Break takes it out.
- Reset Changes undoes today's skips, moves, added breaks and meeting
  choices. Always choices stay.

### The plan and the menu bar agree

- The next break in today's plan shows the time the menu bar gives. The plan
  used to keep the time it drew in the morning, so after a late break it could
  mark one as "Now" while the menu bar counted down to a later one.
- A break is marked "Now" only when it is due.
- Next Up keeps the next break in its list when its planned time has passed.
- When lunch opens before the next break, the menu bar says "Lunch at 11:30"
  and counts down to lunch. The break follows it in the plan.

### Polish and hardening

- Esc while dragging a break on the calendar no longer stays installed after the drag is cancelled or the calendar leaves the screen.
- A balance interval with a zero length, and a grip target of zero, no longer divide by zero. Rest between grip sets follows the session timer, so pause freezes the countdown, and the rest shows the seconds left.
- Sweeping across the mood grid keeps the hover ring on the tile under the pointer.
- Return on the break overlay starts the first option on the page you are looking at. Keys 1, 2 and 3 start those options. Space counts a rep, and minus takes one back.
- A running session no longer redraws the journal, the plan or the summaries every second. The session window and the status-card countdown keep the one-second clock.
- Today's calendar is reused until the minute or the day changes. The menu bar icon is read from disk once. Camera and microphone checks run off the main thread. The daily backup encodes on the save queue.
- Cards in dark mode cast a dark shadow. Buttons, break choices, Next Up rows and movable calendar blocks respond to the pointer. The breathing square has a halo that follows the breath, and Reduce Motion holds it still.
- The week chart marks today. The stress chart has a soft fill, 0/50/100 labels, and a readout under the pointer.
- Closing the window is described as leaving Dayline in the menu bar. Quit is the Dayline menu.
- On Today, the list of what is not in the top three starts folded to one row, with Show Why to open it. A score bar's parts sit 1 pt apart, and its tooltip gives each part's points.
- The coach can bold the one time or number that matters most in a reply, its turns carry a sparkles badge, and an empty conversation offers three starters that send with one tap.
- Ask Your Own Question in Summaries offers three starter questions about the chosen range, such as "When do I skip breaks?".
- Box breathing and other break sessions start when you click, not up to ten seconds earlier. The breathing square no longer opens partway into its first cycle.

### Symbols that answer back

- The tick bounces once when a break or session finishes and when a check-in
  is saved.
- The activity figure bounces once when the break overlay arrives and when the
  heads-up pill shrinks to its countdown.
- The sparkles pulse while an AI insight is being written.
- When an activity target is met, its symbol turns into the tick.
- With Reduce Motion on, nothing bounces and the tick fades in instead.

### AI insights from models that think first

- With a custom endpoint, a model that reasons before answering could spend
  the whole token limit on reasoning, and every insight failed with "the
  answer was cut off by the token limit". Dayline now asks once more with room
  for the reasoning. The journal's reflection paragraph does the same.

## 1.2.3 — 2026-12-01

### A heads-up before a break

- Two minutes before a break comes due, a small pill drops from the top centre
  of the screen: "Break in 2 min · Box Breathing". After six seconds it
  shrinks to a countdown that stays until the break is due.
- Click it to start the break now. Point at it for Start Now and Snooze.
- On a MacBook with a notch it hangs from the notch, as wide as the notch at
  rest. Elsewhere it sits in the middle of the menu bar.
- A snoozed break gets the same pill before it comes back.
- It stays away in a meeting, a call, a Focus block, while the screen is shared
  or mirrored, over a full-screen app, and on a day off or after the day ends.
  It never takes keyboard focus.
- Settings › Breaks › Escalation › Heads-up before a break: Off, 1, 2 (the
  default) or 5 minutes.
- Snooze in the Break menu now works while the heads-up is showing.

### Move a planned break

- Right-click a planned break › Move To lists today's free times that fit, on
  the quarter hour, nearest first. In the Overview calendar you can also drag
  a dashed break up or down: the times it may land on light up and it snaps to
  five minutes. Esc cancels.
- The break moves there with its exercise and any pin, and shows "Moved".
  Move Back undoes it. The other breaks keep their times.
- A break may go in free time inside work hours, at least five minutes from
  now, and no closer to the breaks either side than the shortest interval.
- If a meeting later lands on the new time, the break goes back and the
  popover says so. Moves are for today only; ending the day clears them.

### Out-of-office days are not meetings

- An event that runs midnight to midnight, or a day or longer, now counts as
  all-day, even when the calendar sends it as a timed event. Google's
  out-of-office blocks arrive that way.
- It sits in the all-day strip, and it no longer pauses Dayline, fills the
  calendar or leaves no room for breaks.

### Skip a break that is still ahead

- Right-click a planned break, in the day calendar or in Today's Plan, and
  choose Skip This Break and a reason. That one break is dropped; the breaks
  before and after keep their times.
- The break stays on the day, greyed, as Skipped with its reason. Restore
  Break on the same menu brings it back until its slot has passed.
- No prompt comes due inside a skipped slot. The next one arrives where the
  next planned break already was.
- It counts as a skipped break, and Dayline learns the hour from it. No
  exercise is held back, because none was offered.

### A real Mac menu bar

- New Day, Break and View menus. Everything the popover can do is now in the
  menu bar: start or end the day, take today off, start a focus block, start,
  snooze or skip a break, check in, write a journal entry.
- A command that does not apply right now is greyed out instead of missing, so
  the menus always look the same.
- The sections of the window are on ⌘1 to ⌘6, and View › Hide Sidebar is ⌃⌘S.
  ⌘P, ⌘F, ⌘G, ⌘E, ⌘J and ⌘Y went back to Print and Find, which they had been
  taken from.
- Buttons and menu items are in Title Case, the way the rest of macOS writes
  them: Start Break, Snooze 10 Minutes, Check In…

### A window that works like a Mac window

- The main window has the standard Mac sidebar, grouped into Today (Overview,
  Plan), Log (Activities, Journal) and Review (Summaries, Meetings). Hide it
  from the toolbar or with ⌃⌘S.
- The toolbar shows where you are and today's date, with Check In… and Start
  Break one click away.
- Settings is the last row of the sidebar, and also in the Dayline menu (⌘,)
  and behind the gear in the popover.
- Start Day, every other primary button and the sidebar icons are Bitcoin
  orange (#F7931A). The icons were green, the colour Dayline keeps for
  running and done.
- A Help menu, with the search field macOS adds to it: type the name of any
  command to find it. Dayline Help (⌘?) opens the README.

### Settings

- Settings looks and behaves like System Settings: a sidebar of eight panes
  (General, Schedule, Breaks, Equipment, Calendar, Garmin, Journal, AI), each
  a list of grouped rows, with the pane's name in the toolbar.
- Settings reopens on the pane you last used.
- A switch now always means "this whole feature, on or off", and a checkbox
  always means "this item in a list". Workdays, calendars, exercises,
  standing-call rules and check-ins are checkboxes.
- Equipment: one Use built-in equipment switch over the list of what you own.
  Switching it off dims the list and keeps your ticks for when you switch it
  back on. Each row has a trash button, and Remove on right-click. Add
  Equipment… adds equipment of your own and puts the cursor in its name.
  Every row, built-in included, has its name right in the row and a Details…
  button: for built-in equipment, each exercise it brings with its length,
  rhythm, reps or rounds, intensity and steps. Once a built-in piece is
  removed, it is offered back under Add Equipment first.
- Time fields in Settings (Wind-down, work hours, lunch) showed the time on
  two lines beside a stray "9:". They show it on one line again.
- Standing-call rules choose Include or Exclude from a pop-up.
- If calendar access was refused, Settings offers Open Privacy Settings…,
  the only place macOS lets you change it.

### When something is missing

- Screens that depend on something that is not there now say so, and offer the
  one thing that fixes it: Set Up Garmin… or Retry, Open Privacy Settings… for
  a refused calendar, Add Key… for AI insights.
- A day off and a weekday with no work hours say that nothing is planned,
  instead of showing an empty plan.
- The first time you open Dayline, the Overview says what to do first.
- Clock times, table labels and buttons make room for longer text (a 12-hour
  clock, a longer word) instead of cutting it off. Table columns that cannot
  grow show the full text when you point at them.

### Easier to read

- Skip, Delete and error messages are a darker red that passes the contrast
  standard. The old red did not.
- Four text levels that look different from one another, instead of two greys
  that were hard to tell apart.
- The small print on an amber, green or red card takes the card's colour
  instead of grey.
- Times and countdowns are in the system font with fixed-width digits, not a
  typewriter face.

### The day as a calendar

- The Overview opens on a day calendar, like every other calendar you use:
  meetings, lunch, the breaks you took, the one that is due and the ones still
  planned, with a line for now. It replaces the five big-number tiles.
- The calendar covers your work hours and stretches to fit anything outside
  them. Overlapping meetings sit side by side; past items fade.
- Next to it: the break that is due or next, today's goals as bars with the
  numbers written out, and your streaks.

### A calmer popover

- One status card with one clear action, instead of up to four cards stacked.
- The title is how far into the day you are ("3 h 12 min in"), with the date
  and your pace under it ("On pace for 5 of 6 breaks").
- Next Up shows the next three things on the plan as calendar rows.
- Goals are four bars with their numbers, replacing the four rings.
- Everything waiting on you (breaks to confirm, the wind-down, lunch,
  yesterday's wrap-up, a call to stand for) is one row with a Review… menu.
- The footer is one row: Focus, Take Today Off and Settings.
- The Garmin tiles and the Friday week card moved out of the popover; both
  are in Summaries.

### Right-click

- Right-click a planned break to change its exercise, pin it or open it in the
  plan; a meeting to open it in Calendar or choose standing or seated; an
  activity to edit or delete it; a journal entry to copy or delete it.
- Deleting a journal entry now asks first.

### The break overlay

- It arrives in one movement: the background fades in and the card rises with
  everything on it. With Reduce Motion on, it only fades.
- Shorter: the exercise, then one line with the length, the type and the
  reason. Return starts the break and Esc hides the overlay, and both keys
  are shown.

### One visual system

- Four text sizes instead of fourteen: 11, 13, 15 and 22 pt. Nothing is
  smaller than 11 pt any more.
- Spacing sits on one scale (4, 8, 12, 16, 24, 32), so cards and rows line up
  from screen to screen.
- No more ALL-CAPS labels. Section headings are in Title Case, and the date on
  the Overview moved into the line under the title.
- The menu bar icon is monochrome like its neighbours. It turns orange and
  says "Due" only when a break is due, and red when the break is overdue.
- Journal answers sit in a soft filled block instead of beside a grey stripe.

### Faster to the touch

- Every button dips slightly when pressed.
- Switching section, Settings tab or Summaries tab is instant. The fades are
  gone from anything you do many times a day.
- The break overlay's close button is easier to hit.

### For contributors

- `docs/DESIGN.md` holds the design rules: colours with their contrast, type,
  spacing, motion, wording and what not to build.

### The day starts when you say so

- The day no longer starts silently at the first minute of work hours. After
  five minutes of activity, from two hours before work hours, a small card in
  the corner of the screen asks "Has your workday started?". Start day begins
  the day from when the activity began, Not yet asks again in 30 minutes, and
  Day off silences it for the day. The Start day button works as before.
- When the AI break plan arrives, the same card says so, with the plan's note
  and the next break, and opens Today's plan.
- The AI break plan never arrived from a custom endpoint running a reasoning
  model: the answer was cut off by the token limit, twice a day, silently. A
  cut-off plan is now asked for once more with room to think, and a failed
  request shows its reason and "Try again" on Today's plan.

### Pause or end anything, from anywhere

- A running activity can be ended, paused or stopped without credit from the
  popover and from the menu bar's right-click menu, not only from the session
  window. Standing blocks in compact mode never opened that window.
- "Meeting ended" for a meeting that finishes early: the meeting is cut at that
  moment, breaks stop waiting for its calendar end, and a standing or walking
  session started for the call ends with it, counting the time so far. Your
  calendar is not changed.

### Edit today's plan

- Each meeting in Today's plan has a menu on its chip: take it at the standing
  desk, on the walking pad, or sitting. The choice applies to that one meeting
  and wins over your standing rules, which stay as they are. "Use my rules"
  puts it back. A meeting no rule matched can be picked for standing too.
- The reminder and the popover card follow the choice. A meeting stays editable
  until it ends or you start a session for it.

### The mix you want

- Activity targets. Settings → Breaks → Activity targets takes an amount for
  each activity, in sessions or minutes, per day or per week: mat mobility once
  a day, grips three times a week, 30 minutes on the walking pad. Whatever is
  behind for the time of day is suggested first and the card says why. A met
  target, or one on pace, leaves the rotation alone. Lunch, high stress and
  anything turned down today still decide first.
- A walking-pad or standing target makes that block a break of its own when the
  gap is long enough, and keeps it on offer after the moved-minutes goal is met.
- The overview lists each target with its progress, and the model behind the AI
  plan is told what is behind.
- Summaries → Week has an Activity mix card: sessions, minutes and a count per
  day for every activity, with weekly targets as progress and daily targets as
  the days they were met. A past week is judged by the targets it was lived
  with.

### Break slots you can see and change

- Today's plan shows a slot where each break is expected: one interval after
  the day starts, then one after another. A break that falls due in a meeting
  moves to the end of it, and lunch counts as a break. Before, a three-hour gap
  showed a single "Movement break".
- Each slot names the exercise the engine is likely to pick, run forward
  through the day so the plan shows a mix. It is a forecast: stress, Body
  Battery and what you skip can change it. A passed slot shows what you did.
- The slot's chip is a menu of the exercises that fit. Pick one and it wins
  over the rules and the AI plan for that break. Lunch and high stress still
  come first. "Let Dayline choose" hands the slot back. Pins are for today.
- The popover's "Up next" names the likely exercise too.

### Can today work?

- A card at the top of Today's plan compares the rest of the calendar with the
  targets: room for breaks, standing minutes, lunch, and each daily activity
  target. When the standing goal is out of reach as planned, it names the calls
  to stand for, longest first, and one click sets them. Your rules and your
  calendar stay as they are.
- The overview shows one line, and only when something does not fit.

### Catch-up pacing

- A whole break behind for the time of day, the next one comes at the short end
  of "Move every". A whole break ahead, or the target met, at the long end.
  Never outside the range. Stress, Body Battery, sleep and a usually busy hour
  still decide first. Settings → Breaks → Learning has the switch, and the card
  says when pacing moved a break.

### Away from the screen, and your own activities

- Three new exercises: Walk outside (10 to 20 minutes, counts in full as moved
  time), Eye rest and Water refill. They take their turn in the rotation, can
  be switched off like any exercise, and have `dayline://break/outside`,
  `/eyes` and `/water` links.
- An activity you added can have steps, one per line, and an intensity. With
  steps, a short session shows them as cards. A strong activity is held back on
  a low-energy day, like squats.

### Always-on microphones

- Dictation apps that keep the microphone open all day (Hex, Wispr Flow,
  superwhisper, MacWhisper, VoiceInk, macOS Dictation) no longer pause
  escalation. Before, a desk microphone held open for dictation looked like an
  endless call and no break ever arrived.
- When another app that is not a call holds the microphone, the popover names
  it and offers "Don't pause for …". Settings → Breaks → Ignore microphones
  lists the apps you added and removes them again.

### The engine learns

- Exercises you keep turning down are suggested last, and breaks are spaced
  further apart in hours you usually skip as busy. Lunch and Garmin readings
  still decide first. Settings → Breaks has the switch and lists every change.
- A busy skip in a usually busy hour waits for the next hour instead of asking
  again in 20 minutes.
- Every exercise gets a turn. The pick is whatever fits the gap and was done
  least today, then longest ago, so equipment you added yourself (a resistance
  band, say) comes up instead of squats and grips alternating forever. Mat
  mobility is part of the normal rotation too.
- The walking pad and standing block stop being suggested once the moved-minutes
  goal is met, and after you answer one with "Already moved". Before, a short
  night or a low Body Battery suggested the walking pad at every break, however
  much you had already walked.
- An exercise skipped as "Not feeling it" or "Already moved" is not offered
  again that day unless nothing else fits.
- On a low-energy day the plan's gentle picks are kept and only its hard sets
  are replaced. The model is also told what you did and turned down today.

### Mood and energy

- A check-in saves with one tap on the grid. The word is optional.
- Every square has its own four words instead of six shared by the whole
  quadrant; the rest of the quadrant is behind "More words". 64 words in all,
  including every word from before.
- Pick up to three words, for days that are Focused and Weary at once.
- Type your own word. It is offered again in that quadrant, and the words you
  use most come first. A typed word is never sent to an AI provider.
- "What is driving it?": Sleep, Workload, People, Health, Exercise, Food, Home
  or Weather, as many as apply. Patterns compares days that name a driver with
  days that name a different one, and the drivers are part of the journal
  export and the AI dataset.
- Your last check-in is drawn as a dashed outline on the grid, so "better or
  worse than this morning" has something to stand on.

### Patterns

- A Patterns tab in Summaries shows stress and Body Battery before and after
  each kind of break, next to what happens around a skipped one.
- Day-level patterns from your own data: meetings against mood and energy,
  sleep against skipped breaks, lunch against energy, breaks against stress.

### Meeting trim and lunch hold

- When next week is over the limit, the Meetings tab lists what to decline,
  answer or halve, and the open blocks worth protecting. Copy the list in one
  click.
- Optional lunch hold: one busy "Lunch" event a day in a calendar you pick.
  Off by default, and the only thing Dayline writes to a calendar.

### AI settings and models

- "Let the plan choose the exercise" in Settings → AI takes the break plan out
  of shadow mode, with the agreement rate beside it.
- The reflection paragraph toggle now works. After a reflection, one request
  adds a short paragraph to the journal entry, marked as AI and removable.
- Defaults are `claude-opus-5-5` and `gpt-5-mini`. A stored old default moves
  forward; a model you chose stays.
- Requests match what current models accept: no sampling parameters for Claude
  or OpenAI, room for the model's own reasoning, low effort for quick requests.

### Automation, appearance, travel

- `dayline://` links for breaks, focus, journal entries and screens.
- Dark mode. Settings → General: System, Light or Dark.
- A time zone change is noticed and announced. Work hours follow local time,
  logged days keep their date, and a day in progress travels with you.

### AI break planning

- An opt-in morning plan asks the model once a workday to choose exercises for
  today's free gaps. Answers are checked against the exercise catalog and the
  gaps before storage, and ignored in shadow mode until you let the plan choose.
- "What should I do now" and "Pick something else" offer an on-demand suggestion
  in the popover, cached per gap and rate limited. Missing, stale, slow or
  invalid answers fall back to the rules.
- Break planning has its own busy flag, error and attempt record, so it never
  delays or appears in the weekly insight flow.
- Lunch stays with the lunch rule: the plan never supplies it. A plan that a
  settings change made stale is requested again once. In shadow mode Settings
  shows how often the rules agreed with the plan.
- Skipping a planned break moves on to the plan's next exercise instead of
  offering the same one again. A suggestion asked for before a break is due
  gives way to a stress, Body Battery, sleep or lunch rule when it comes due.

### Reliability and data safety

- Saves encode and write off the main thread, and `state.json` and the daily
  backup share one compact format. Quit, restore and clear-sample still flush
  synchronously so nothing is lost on exit.
- A corrupt store is quarantined rather than discarded: the newest usable
  backup is restored and the file it replaced is kept beside it.
- Field-level lossy decoding keeps a partly damaged day or setting instead of
  dropping the whole state.
- Break notifications carry the moment they were due, so an old banner can no
  longer snooze or skip a later break.
- Garmin sign-out only disconnects when the token is actually gone; a refused
  keychain deletion is reported instead of silently wiping the connection.
- Overnight work windows, manual-start plans and partial meeting overlap are
  handled, and ad-hoc or back-to-back minutes are no longer credited twice.
- Loading sample data no longer merges into real data, and clearing it restores
  the parked copy exactly as it was.
- Health history is capped at 400 days and weekly insights at 450; journals,
  breaks and check-ins are never pruned. IDs are 128-bit, not 32.
- The calendar permission prompt appears again. The ad-hoc build no longer
  enables the hardened runtime, which made macOS suppress the dialog and leave
  the request unanswered.

### Meetings

- An unanswered invitation now counts in occupied hours, load and conflicts, and
  stops counting only once it is declined. The headline shows scheduled meetings
  split into accepted, tentative and unanswered.

### Interface

- Rings ease to a new value and show a checkmark at target, with Reduce Motion
  support. The session confirmation ring reads "+15 → 95 of 120 min".
- The break overlay fades in, takes keyboard focus, starts with Return and
  dismisses with Esc. It rebuilds when displays change and hides once the
  decision is no longer an overlay.
- The menu bar shows what is happening with coloured icons: a green breathing
  glyph or timer during a session, an orange bell when a break is due, a red
  warning for meeting load and an orange progress arc for standing minutes.
  The icon and its label are no longer black on a dark menu bar.
- A Friday "Your week" card shows standing time against last week, the best
  day, streak dots and the most common mood.
- The heatmap gains an outlined today cell, hover highlight, a crossfade when
  switching metrics, and a ghost grid that explains it fills in as you go.
- The popover keeps one state card, Journal and Check-in near the top, and
  moves Focus and Off today into the footer.
- Body Battery is dashed so the stress curves do not rely on hue alone. Page
  titles and big numbers use rounded type, small labels are larger, and the
  sharper empty states and copy are softened.
- Settings and the other auxiliary windows come to the front on the first
  click. The app used to activate after ordering the window, which let AppKit
  raise the main window over it, so the window flashed and fell behind.

### Accessibility

- Icon-only buttons and previously unlabelled toggles and number fields carry
  labels.
- Every heatmap cell is a labelled button with its date and value, each ring is
  one element with a percentage, the stress chart reads out its range and break
  count, and breathing phases are announced to VoiceOver.

### Performance

- The heatmap and AI summaries each build one index; streaks, weekday averages
  and off days use dictionaries instead of linear scans.
- The clock publishes separately from the model, so a view redraws only when
  the time it shows changes. A running session uses a one-second ticker and
  allows idle sleep.
- Calendar reads are reused and observer reloads throttled; the journal list is
  lazy and health lookups are memoised.

### Quality

- 1,055 behavioural checks pass on the release build, including corrupt-store
  recovery, partial call overlap, DST days, ISO week keys, retry handling,
  heatmap performance budgets, the plan parser, engine precedence, dataset
  privacy, the scripted transport limits, activity targets, break slots and
  pins, feasibility, pacing and the weekly mix.
- CI builds with warnings as errors and strict concurrency, runs ShellCheck,
  plist and Python syntax checks, watches pushes to `master` on the current
  macOS runner image, and uploads a DMG only after the checks pass.

## 1.2.2 — 2026-11-30

### Interface

- The standing/walking card on the overview, day summary and reflection turns
  sage green once the day's target is reached, matching the goal list.
- The plan timeline highlights whatever is running now and falls forward to the
  next item between blocks, so the current focus never disappears. What has
  already passed is dimmed.

### Quality

- 273 behavioural checks pass on the release build.

## 1.2.1 — 2026-11-30

### Sessions and credit

- Any activity can be started on demand, not just the one the engine picked:
  standing block, walking pad, lunch or a short break, at a preset or custom
  length. It credits the confirmed window and reschedules the next break like
  any other session.
- A standing block, walking pad, lunch or custom activity is labelled as that
  instead of "in a break", so a session that is still work reads as work in the
  window, the menu bar and the overview.

### Interface

- Box breathing turns the corner with each phase: in across the top, hold down
  the right, out along the bottom and hold up the left, even with a custom
  rhythm.
- The time field opens a searchable quarter-hour list with an exact-minute
  option, instead of a clock face.

### Quality

- 273 behavioural checks, including breathing geometry and active-session
  wording.

## 1.2 — 2026-11-30

### Sessions and credit

- A session counts only between an explicit start and an explicit end.
  Suggestions, plans and calendar events never credit themselves.
- Standing and walking now share one moved-minutes bucket, so a session is
  never counted twice.
- New session controls: pause, resume, add five minutes, stop without credit,
  and close the window while the timer keeps running.
- Time-up confirmations survive relaunch and midnight. "Decide later" keeps a
  session in the confirmation inbox instead of losing it.
- Late starts are capped at the end of the block. Paused time is never
  credited, and manual sessions can be added, edited, deleted or undone.

### Reliability

- State schema 4 with migrations. Saves are compact and written off the main
  thread; quit flushes the queue before exit.
- Daily backups, corrupt-file quarantine and recovery, plus a diagnostics
  export and a Settings health check.
- Garmin sync has a timeout, drains both pipes and reports warnings without
  blocking a break. Tokens live only in the macOS Keychain: the helper receives
  them on stdin and never writes them to disk.
- Loading the sample year parks your real state first, and clearing the samples
  restores it instead of deleting a year of records.
- A break that was running at quit is restored on the next launch. Drafts,
  filters and a pending Garmin code survive closing and reopening a window.
- A single-instance lock stops two copies from overwriting the same state.
- Existing 1.1 data skips the new onboarding, keeps its targets for the day in
  progress, and the pre-demo backup is only removed after the restored file is
  safely on disk.
- Custom working days reach the weekly summary and the heat map. The old
  weekend-off setting folds into the per-day schedule once, so turning a
  weekend day on in Settings now sticks, and a weekend you explicitly start
  counts as work instead of a day off. A one-off weekend session counts toward
  the week, while an explicit day off stays out of its totals.
- The Meetings section follows the same custom workweek: a Tuesday–Saturday
  schedule keeps Saturday's calls, a one-off weekend call is counted, and a
  week only freezes once its last workday has ended. Weekly AI insights cover
  the whole week and wait for the last configured workday instead of assuming
  Friday.
- A lunch reminder no longer offers the next break's Start, Snooze and Skip
  actions.
- Backups, journal export and backup restore refuse to run while the sample
  year is loaded, so samples cannot overwrite real records. A calendar
  selection change applies immediately, even when a refresh is already running,
  and rebuilds the frozen meeting weeks from the new selection.
- Finishing onboarding closes its window and opens the main window instead of
  showing step one again.
- Quitting retries a failed background save, and an old session notification
  cannot confirm a different ending that happens to be waiting. An old standing
  banner likewise cannot start or dismiss a different call. Deleting an
  "ate at desk" lunch skip brings the lunch prompt back.
- An active Zoom meeting is a call, not a screen share, so it no longer
  suppresses breaks for its whole length. Adding a session in Summaries uses
  the date of the day being viewed.
- A manually generated insight for the week in progress no longer suppresses
  the automatic end-of-week summary.
- Activities saved by an older build keep their minutes even when newer fields
  are missing. A reflection for an earlier day uses that day's figures, and
  clearing the sample year resumes a session that was running before it.

### Meetings

- A Meetings section in the sidebar: current week, week-over-week comparison,
  next week with a configurable load limit, weekly history, conflicts,
  exceptions and detected calls.
- Occupied hours are the union of meeting intervals; solo blocks, declined,
  free, cancelled and all-day events are excluded.
- Camera and microphone activity in meeting apps is detected, replacing the
  scheduled block when a call overlaps it and counting the rest as ad-hoc.

### Interface

- Desktop window with a sidebar: overview, today's plan, activities, journal,
  summaries and meetings. The menu bar stays for quick actions.
- Activities can be edited after the fact: time, exercise, length and outcome,
  plus add and delete. Totals and goals follow.
- Equipment is user-editable: switch built-ins off, remove what you do not own,
  add it back, or create your own with a name, length and movement flag.
- Notification permission shows its real state: Connected when allowed, and an
  Open Settings link with an explanation when macOS has already recorded a no,
  instead of a button that silently does nothing.
- First-launch onboarding covering privacy, calendar and notification
  permission, and defaults.
- Quick-break submenu, wind-down and lunch cards, a confirmation inbox, and a
  wind-down flow with End day / Keep working / Reflect.
- Plan timeline shows now, done, passed, taken and skipped states.
- Accessibility labels and identifiers across the status item, session,
  confirmation, standing card and onboarding controls.
- Light mode only, with the real version and build in About.

### Quality

- 240 behavioural checks, including session timing, no-double-count cases,
  custom equipment, custom workweeks, recomputed activity totals, backup
  restore, lenient time parsing and AI privacy.
- GitHub Actions workflow runs `make test` on macOS.
- Release DMG packaging restored, with README and decision log kept in sync.

## 1.1.1 — 2026-11-27

- Show the real version in Settings.
- Drop the menu-bar-only wording.

## 1.1 — 2026-11-27

- Desktop window with overview, activities, journal and summaries.
- Editable activities and custom equipment.
- DMG packaging.

## 1.0 — 2026-11-27

- First release: menu-bar workday coach, break engine, guided breaks, journal,
  summaries, optional Garmin and AI insights.
