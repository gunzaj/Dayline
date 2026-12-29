# From asking to noticing

Dec 28, 2026 · Gunther · Status: approved Dec 29, step 1 built

## Problem

Dayline can only believe what I tell it. It doesn't know I got up, so it nags
me right after I moved. It doesn't count the lunch I took. And following every
suggestion it makes still misses the moving goal by a wide margin.

I ran the real engine through simulated workdays, 09:00 to 17:30, default
settings, no Garmin data. "Typical" is 5 calls and 3 hours of meetings.

| What I tested | What happened |
|---|---|
| Coffee 9:40 to 9:55, no button pressed | Notification at 10:00 and a full-screen overlay at 10:02, "48 min seated" |
| Lunch out 12:00 to 12:50, no button pressed | 0 minutes of lunch |
| Closing that one overlay with Esc | No break prompt for the rest of the day |
| Taking the best card at every break, one week | 8 to 39 min of movement a day. The goal is 120 |
| Answering Not Now to every overlay | 8 to 11 full-screen overlays in one day |
| Which card comes first | Box breathing in 33 of 75 breaks. You do it sitting, and it resets the sitting clock |
| Score gap between card 1 and card 3 | 5 points or less in 41 of 75 menus |

Calls are the biggest lever by far. The typical day has 180 minutes of them.
Taking two thirds on my feet meets the whole goal. Breaks alone never did, on any
day I simulated.

## Job to be done

While I'm deep in work, I want Dayline to know what I already did and speak up
only when it matters, so I move enough without managing an app.

## How we'll know it's 5x better

"5x" needs numbers. These are the four I'd use.

| Measure | Today | Target |
|---|---|---|
| Clicks to get a full day recorded | about 30 (my count from the flows) | 6 or less |
| Prompts within 15 min of moving | happens on every unlogged break | 0 |
| Full-screen overlays on a busy day | 8 to 11 | 2 at most |
| Days the 120 min goal is met | unknown, take it from my own history | 4 of 5 |

## What to build, in order

### 1. Fix the clock

Built, not yet run on the Mac. Four defects in the core promise.

- **Being away didn't reset the break timer.** Now 5 minutes with the Mac
  locked or asleep starts a fresh interval. An unlocked Mac nobody touches
  takes 10, because I could be reading. Listening to a call is not being away.
- **One closed or missed overlay silenced the day.** Now it comes back after
  the next interval, or once the call that took it down is over.
- **Lunch never got louder.** Now it sends a notification when the sitting
  timer runs out inside the lunch window. NOT full screen: in the simulation,
  answering Not Now each time brought up to five lunch overlays in one day.
- **Sitting counted as getting up.** Breathing, grips and eye rest no longer
  reset the sitting clock. They buy half an interval.

25 minutes away in the lunch window stops the lunch prompt. Nothing is credited
in this step: no break, no lunch minutes, no moving minutes.

### 2. Credit what it can see

Evidence counts by itself. A plan alone still doesn't.

- Away from the Mac for 5 minutes or more is a break. 25 minutes or more in the
  lunch window is lunch.
- Garmin steps during a call confirm a walking call. Dayline already downloads
  steps and has a threshold setting that nothing uses.
- One line says what was counted, with Undo. No confirmation card.
- With no evidence, such as a standing call without a sensor, ask once at the
  end of the day. One list, one tap.

Risk: away isn't always moving. I could be on the sofa with my phone. Call it
"away", not "walked", and only give moving minutes when steps back it up.

Two old rules to replace here. Ten idle minutes earn up to 5 moving minutes,
even while I sit and listen to a call. And breathing and grips still earn half
their length as moving minutes.

### 3. Make calls the main event

- In the morning, one question: "Which calls on your feet today?" It's already
  filled in with what I usually do.
- Two minutes before each one, a pill: "Walking pad, 30 min". It starts with
  the call and ends with it.
- Breaks fill what's left, instead of carrying the goal.

### 4. One screen, less noise

- Today, Journal and Review replace the seven sections. Overview, Plan and
  Coach answer the same question, so they become Today. Activities, Summaries
  and Meetings become Review.
- A break keeps its three cards. I use them.
- At most two full-screen overlays a day. After two Not Nows, go quiet for two
  hours.
- Ten settings panes become five.

### 5. One change a week

On Monday, Dayline proposes one experiment from my own data: "You skip most
breaks after 15:00. Move them before the 14:00 call this week?" On Friday it
says whether it worked. This gives Coach, Patterns and weekly insights one job.

## Architecture

| Change | What I get | Verdict |
|---|---|---|
| Move to Xcode (free) | Widgets, Shortcuts and Siri actions, normal SwiftUI | Do it with step 4 |
| Developer ID ($99 a year) | Installs with no security warning, permissions that survive updates, auto-update | Only if others will use it |
| Split `AppModel` (4,813 lines, 47 published values, used by 23 files) | Safer changes, prompting that can be tested | Do it step by step, starting with step 1 |
| iPhone and Watch app | Sees movement away from the desk, taps the wrist instead of the screen | After step 3 has proven itself |
| New database | Nothing. A sample year is 1.9 MB and encodes in under 0.1 s | NO |

## NOT in scope

- New exercises, new equipment, more score tuning.
- More work on the desk display until it has run on the real hardware.
- More AI features outside step 5.
- A rewrite. The planning engine and the design system are good.

## Decisions, Dec 29

1. **Can evidence count without a tap?** Yes, starting with step 2. It will
   replace the "Confirmation" rule in `DECISIONS.md`.
2. **One suggestion instead of three?** No. The three cards stay, I got good
   use out of them.
3. **Is this for me or for others?** For me, for now. So no $99 Developer ID,
   no onboarding work and no iPhone app.

## Not verified

- The Mac app itself. The simulation runs the real engine on Linux and copies
  the app's timer rules around it. Screens were read in code, not seen.
- My own setup and history. All numbers use the default activities.
- Whether a Garmin watch counts steps well on a walking pad while typing. Test
  this for one day before building the steps part of step 2.
