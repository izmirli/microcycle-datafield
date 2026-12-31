# Microcycle Transition Data Field

A full-screen Garmin Connect IQ **1-Field Data Field** designed for looped road ultra-marathons (built for **Spartanion Tel Aviv 2027 — 100 km** and reusable for peak long runs and future looped races).

* **Target Device:** Garmin Epix Pro (Gen 2) 47mm (`epix2pro47mm`, `416×416` AMOLED)
* **Connect IQ:** `minApiLevel="4.2.0"` (tested with SDK `9.3.1` / device API `5.2.0`)
* **Permissions:** `UserProfile`, `FitContributor`
* **Full Spec:** See [microcycle-datafield-prd-v2.md](microcycle-datafield-prd-v2.md)

---

## The Strategy

Rather than running continuously until fatigue forces unplanned walks, this data field is built around a **structured microcycle pacing strategy**: deliberate, time-boxed stop/walk transitions taken *before* energy, hydration, or effort drift out of control. These brief resets serve two purposes — keeping fueling consistent on schedule and periodically lowering heart rate and cumulative physiological stress.

Each repeating **macro-cycle** alternates running blocks with two distinct transition tiers:

```text
[ Run X laps ] → Transition A (short) → [ Run X laps ] → Transition B (longer) → repeat
```

* **Micro-Cycle (Running Block):** A fixed number of laps run at controlled effort (with an optional early-race orange `PACE` cue if you creep faster than your target guardrail).
* **Transition A (Short — e.g., `1:30`, Cyan):** A quick technical/hydration stop for liquid fuel and a brief heart-rate drop.
* **Transition B (Longer — e.g., `3:30`, Lilac):** A fuller aid-station reset for solid nutrition, refueling, and deeper stress recovery.

For example, the default Spartanion 100 km configuration uses **5+5 macro-cycles**: run 5 laps → `1:30` Transition A → run 5 laps → `3:30` Transition B, repeated across 10 macro-cycles (with configurable handling for the final partial cycle). Every parameter — lap length, laps per block, blocks per macro-cycle, transition durations/reminders, and gate-to-aid-table distance — can be tuned for shorter looped training runs or other multi-loop races.

---

## Features

* **Segmented Outer Macro-Cycle Ring:** Dynamically sized `LapsPerMicroCycle × MicroCyclesPerMacro` segments placed cleanly beside the top hexagon (`#005500` cycle counter or `"Fin"`) and compact bottom oval lap pill (`#FF5500`). Active segment fills clockwise and proportionally; final partial macro-cycles (`"Fin"`) show only the remaining segments in their normal positions.
* **Contoured Inner Progress Ring:** Precomputed C¹-tangent piecewise analytical track (`2 px` `#555555` base + `6 px` `#FF5500` progress clockwise from 12:00) contoured along flat rounded shelves around both badges with crisp `3–4 px` black separation gaps.
* **Clean Dashboard Typography:** Minimal uppercase `PACE` / `DIST` headers (no `Cycle`, `BPM`, `km`, `AHEAD`, or `BEHIND` clutter), signed Time Delta (`+04:30` green / `0:00` white / `-01:45` red), and solid heart icon + HR colored dynamically from `UserProfile.getHeartRateZones()` (with automatic fallback from `HR_ZONE_SPORT_RUNNING` to `HR_ZONE_SPORT_GENERIC` when Running uses an unconfigured `255` placeholder).
* **Smoothed Pace & Early Speed-Creep Cue:** 12-sample 1 Hz rolling average (`RollingPaceBuffer`) with `"--:--"` low-speed/null guard and buffer flush after each transition. During the first `67%` of `TotalDistanceKm`, `PACE` digits tint `#FF5500` when faster than `MaxEffortPaceSecPerKm` (`>= 5` valid samples).
* **Pending & AMOLED Dark Transition Overlays:**
  * Optional **Gate-to-Table** countdown pill (`"A in 140m"` cyan / `"B in 140m"` lilac) after a delayed post-`LAP` haptic cue (`PostLapAlertDelayMs`).
  * Full-screen `#000000` transition takeover with a thick solid circular border (`#00FFFF` for A / `#CC99FF` for B), stacked reminder text, live wall-clock countdown (`M:SS` strictly on `info.elapsedTime`), and unified course-calculated distance.
* **Fail-Safes & Recovery:**
  * Offset start support (`inOffsetSegment` Lap `0` → Lap `1` → Lap `2`).
  * Double-press debounce (`MinLapDebouncePct` + `MinLapDebounceSec`) and safe pending-transition cancellation via `LAP` (`< 3 s` bounce guard, `>= 3 s` cancel without incrementing laps).
  * Non-blocking missed-lap watchdog banner (`>1,325m / Missed Lap?`) and distance+time cross-checked smart auto-correction.
  * Configurable `FinalHeavyTransitionMode` (`0 = Normal B`, `1 = Downgrade B to A`, `2 = Skip Completely`) and clean `DONE` state (never triggers a transition at the finish gate).
  * On-device `Menu2` (`+1 Lap`, `-1 Lap`, `Cancel Active Transition`).
* **Persistence & Custom `.FIT` Logging:**
  * `Application.Storage` state recovery keyed by activity `startTime` epoch (cleared only on `onTimerReset()` or epoch mismatch).
  * Records 3 developer fields when `timerState == TIMER_STATE_ON`: `course_dist_km` (`FLOAT`, km), `course_lap` (`UINT16`, lap), and `trans_state` (`UINT8`, `0..4`).

---

## Project Layout

```text
├── manifest.xml                  # App UUID, epix2pro47mm, minApiLevel 4.2.0, permissions
├── monkey.jungle                 # source;tests and resources (keeps examples/misc excluded)
├── microcycle-datafield-prd-v2.md
├── resources/
│   ├── drawables/                # launcher_icon.png & drawables.xml
│   ├── fitcontributions.xml      # Garmin Connect chart definitions for 3 FIT fields
│   ├── properties.xml            # 22 configurable defaults across 4 sections
│   ├── settings.xml              # Garmin Connect Mobile settings schema
│   └── strings.xml               # UI, settings, Menu2, and FIT labels
├── source/
│   ├── MicrocycleApp.mc          # AppBase, getSettingsView(), non-destructive onSettingsChanged()
│   ├── MicrocycleSettingsMenu.mc # WatchUi.Menu2 (+1 Lap, -1 Lap, Cancel Active Transition)
│   ├── MicrocycleView.mc         # DataField lifecycle, compute() vs onUpdate(), HR zones, Storage
│   ├── RaceStateEngine.mc        # Pure testable state machine (all lap, transition & alert rules)
│   ├── Config.mc                 # Validated settings loader, HH:MM parser & float-safe totalLaps
│   ├── RollingPaceBuffer.mc      # 12-sample 1 Hz rolling pace buffer & transition flush
│   ├── RingRenderer.mc           # Precomputed outer/inner rings, badges, heart, overlays & banners
│   ├── AlertManager.mc           # Guarded Attention.vibrate() / playTone() cues
│   └── FitRecorder.mc            # FitContributor record-level logging wrapper
└── tests/
    └── RaceStateEngineTest.mc    # 13 (:test) Toybox.Test unit tests
```

---

## Build, Test & Simulator

Set `$SDK_BIN` to your Connect IQ SDK `bin/` folder (e.g. `%APPDATA%\Garmin\ConnectIQ\Sdks\connectiq-sdk-win-9.3.1-...\bin`) and `$DEV_KEY` to your private developer key path (kept outside the repo).

### 1. Build
```powershell
# Release build for sideloading to watch (-l 3 strict typecheck, -w warnings, -r release)
& "$SDK_BIN\monkeyc.bat" -d epix2pro47mm -f monkey.jungle -o build\microcycle.prg -y "$DEV_KEY" -l 3 -w -r

# Unit test build
& "$SDK_BIN\monkeyc.bat" -d epix2pro47mm -f monkey.jungle -o build\microcycle-test.prg -y "$DEV_KEY" -l 3 -w -t
```

### 2. Run Unit Tests (`13` tests via `Toybox.Test`)
Start `simulator.exe`, then run:
```powershell
& "$SDK_BIN\monkeydo.bat" "$PWD\build\microcycle-test.prg" epix2pro47mm /t
```

### 3. Run in Simulator with App Settings JSON
To enable **File → Edit Persistent Storage → Edit Application.Properties data** inside the simulator, push the generated settings sidecar via `MonkeyDoDeux -a`:
```powershell
java -classpath "$SDK_BIN\monkeybrains.jar" com.garmin.monkeybrains.monkeydodeux.MonkeyDoDeux `
  -f "$PWD\build\microcycle.prg" -d epix2pro47mm -s "$SDK_BIN\shell.exe" `
  -a "$PWD\build\microcycle-settings.json;GARMIN/Settings/MICROCYCLE-settings.json"
```
* **In-activity `Menu2` in simulator:** **Settings → Trigger App Settings**
* **HR zones in simulator:** **Settings → Set User Profile** (automatically picked up via the generic fallback)

---

## Sideloading to Epix Pro (Gen 2) 47mm

> **Note:** Garmin Connect Mobile only shows App Settings for Store / Beta-Store apps. For USB sideloaded `.prg` files, edit the default values in `resources/properties.xml` before compiling.

1. Connect the watch via USB.
2. Copy `build\microcycle.prg` directly into:
   `Internal Storage\GARMIN\Apps\` *(alongside existing files — not inside any subfolder)*.
3. Safely unplug the watch; **Microcycle** registers automatically.

### Critical Watch Activity Profile Checklist
Create a dedicated copy of the **Run** profile (e.g., `Spartanion 100K`) with:
* **Auto Lap: OFF** *(required — native `1.00 km` auto-lap collides with manual gate presses)*
* **Auto Pause: OFF** *(prevents pausing while walking/standing at aid tables)*
* **Lap Key: ON**
* **Structured Workout: NONE**
* **Data Screen:** **1-Field** full-screen layout → **Connect IQ Fields → Microcycle**
* **Start-Line Check:** Confirm the `READY` screen matches your configured total distance, lap length, offset, gate-to-table distance, transition durations, and target time.
