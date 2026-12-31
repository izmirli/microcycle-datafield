# Microcycle Transition Connect IQ Data Field — PRD (v2)

You are an expert Garmin Connect IQ developer specializing in Monkey C, the Garmin Connect IQ SDK, and building high-performance, rock-solid Data Fields for ultra-marathon events.

I want to build a custom Garmin Connect IQ **Data Field** (1-field full-screen layout) tailored for my **Garmin Epix Pro (Gen 2) 47mm** (`416×416` AMOLED, touchscreen + 5 physical buttons). The field will guide and pace me through a 100 km multi-short-loop road ultra-marathon and serve as a reusable tool during peak training long runs and future looped races.

---

## 1. RACE & TRAINING CONTEXT (SYSTEM ARCHITECTURE)

* **Target Event:** Spartanion Tel Aviv 2027 — 100 km road race on a certified flat paved loop in Ariel Sharon Park (Havat Shalem), run counter-clockwise with no direction reversals (`< 1 m` cumulative elevation per lap). Dedicated runner restrooms are positioned right along the course.
* **Target Time:** Sub-12 hours (requires gross average pace `< 7:12 min/km`; A-plan target `11:15`, preserving a `~45 min` buffer).
* **Hardware & SDK Target (MVP Scope):**
  * Primary target: **Garmin Epix Pro (Gen 2) 47mm** (`416×416` AMOLED, Connect IQ System 6 / 7, API Level `4.2+`, `~128 KB+` Data Field RAM).
  * **Drop legacy `< 32 KB` watch support from MVP scope** so the architecture stays clean, readable, and robust (`Menu2`, `FitContributor`, `Storage`, precomputed ring geometry).
* **Memory & Efficiency:** Lightweight, battery-conscious over a 12-hour race (starting midday and finishing ~5 hours after sunset), with all static geometry precomputed in `onLayout(dc)` and fast `< 2 ms` redraws in `onUpdate(dc)`.
* **Course & Distance Logic:**
  * Fixed Loop Distance: `1075.0 m` (provisional pending official measurement; configurable).
  * Start Offset Distance: `~25.0 m` (provisional pending official measurement; configurable, default `0.0` for standard looped runs).
  * Total Race Distance: `100.0 km` (configurable, e.g., `48.0 km` or `30.0 km` for training runs).
  * **Total Laps Calculation (Float-Safe):**
    ```monkeyc
    totalLaps = Math.ceil((totalDistanceMeters - startOffsetMeters - 0.5) / lapDistanceMeters).toNumber();
    ```
    Subtracting a `0.5 m` epsilon prevents IEEE-754 floating-point drift from turning an exact multiple (e.g., `(100000 - 25) / 1075 = 93.0`) into `94`.
  * **Gate-to-Aid-Station Distance:** The timing gate sits on the eastern straight while personal aid tables (*"שולחנות רצים - לפי מקצים"*) sit further along the northern straight past the NE corner, roughly `~110–150 m` beyond the gate (provisional; exact distance to be measured to the assigned table).
* **Cycle & Transition Architecture:**
  * **Micro-Cycle:** `5` laps each (`~5.38 km`, configurable).
  * **Macro-Cycle:** `10` laps total (`~10.75 km`; `2` micro-cycles, configurable). Total macro-cycles = `ceil(totalLaps / (lapsPerMicroCycle * microCyclesPerMacro))` — yielding **10 macro-cycles** for the provisional 93-lap race (9 full cycles + 1 final partial 3-lap cycle).
  * **Transition Types (Fixed Time-Based):**
    * **Transition A (Technical / Hydration):** End of Lap 5 of a macro-cycle. Quick grab + **90 s (`1:30`)** fixed budget throughout the race. Accent color: **Cyan `#00FFFF`**.
    * **Transition B (Solid Food / Aid Station):** End of Lap 10 of a macro-cycle. Solid nutrition + **210 s (`3:30`)** fixed budget throughout the race. Accent color: **Lilac `#CC99FF`** (64-color RGB222 fallback: `#AA55FF`).
  * **Special Rules & Exceptions:**
    * **Segment 0 (Start Offset):** From start line to first gate crossing (provisional `~25 m`). Displayed as Lap `0` and Cycle `0/10`. Continuous run through the gate; the first manual LAP press completes Lap 0 and starts Lap 1 of Cycle `1/10` (Micro-Cycle 1A).
    * **End-of-Race Exception (e.g., Lap 90 of 93):** When remaining laps after a Transition B boundary are `<= LapsPerMicroCycle` (final 3 laps: 91, 92, 93), apply `FinalHeavyTransitionMode` (default: downgrade B to Transition A `1:30`; configurable to Normal B or Skip completely). During this final partial macro-cycle, display `"Fin"` instead of `"10/10"` in the top hexagon.
    * **Race Finished State (`completedLaps >= totalLaps`):** Enter a clean `"DONE"` state upon completing the final lap — **never trigger a transition at the finish gate**.

---

## 2. CORE FEATURES & LOGIC

### A. Pre-Activity Settings (Garmin Connect Mobile `properties.xml` / `settings.xml`)
Group settings cleanly into 4 sections so race-eve configuration is fast and error-free. `AppBase.onSettingsChanged()` **must hot-reload updated settings without resetting `completedLaps` or active state**, guard against malformed/invalid values (e.g., `LapDistanceMeters <= 0`, non-positive cycle counts, or malformed `TargetFinishTime` → fall back to safe defaults), and flag ring geometry for recomputation (`geometryDirty = true`) if `LapsPerMicroCycle` or `MicroCyclesPerMacro` changes.

**1. Course & Race**
1. `TotalDistanceKm`: Float (Default: `100.0`).
2. `LapDistanceMeters`: Float (Default: `1075.0`).
3. `StartOffsetMeters`: Float (Default: `0.0`; set to provisional `25.0` or final measured offset for Spartanion).
4. `GateToTableDistanceMeters`: Float (Default: `0.0`; set to measured gate-to-table distance minus ~5–10 m, e.g., `140.0` provisional for Spartanion).

**2. Cycles & Transitions**
5. `LapsPerMicroCycle`: Number (Default: `5`).
6. `MicroCyclesPerMacro`: Number (Default: `2`, alternating A and B = 10 laps per macro-cycle).
7. `TransitionASec`: Number (Default: `90`).
8. `TransitionBSec`: Number (Default: `210`).
9. `TransitionAMsg`: String (Default: `"Liquid Food"`).
10. `TransitionBMsg`: String (Default: `"Solid Food"`).
11. `FinalHeavyTransitionMode`: List/Number (Default: `1` — `0 = Normal B`, `1 = Downgrade B to A`, `2 = Skip Completely`).

**3. Pacing & Guardrails**
12. `EnableTimeDelta`: Boolean (Default: `true`).
13. `TargetFinishTime`: String in `HH:MM` format (Default: `"11:15"`, parsed to seconds; used with `TotalDistanceKm` to compute exact gross target pace without rounding drift).
14. `MaxEffortPaceSecPerKm`: Number (Default: `365` → `6:05 min/km`; `0` disables). Early-race speed-creep guardrail active during the first `67%` of `TotalDistanceKm` (67 km on a 100 km race).

**4. Fail-Safe & Alert Tuning**
15. `PreTransitionAlertDistance`: Number (Default: `0` — disabled when `GateToTableDistanceMeters > 0`; set e.g. `100` m before gate for courses without a gate-to-table offset).
16. `PostLapAlertDelayMs`: Number (Default: `1500`, range `1000–2000` — separates post-gate transition cue from native Garmin LAP buzz; implement via ~2 ticks of 1 Hz `compute()`).
17. `MissedLapThresholdMeters`: Number (Default: `250` m above `LapDistanceMeters`).
18. `AlertTimeoutSec`: Number (Default: `10`, range `5–25` — auto-dismiss duration for non-transition banners such as Missed Lap and Auto-Correction toasts).
19. `AutoCorrectThresholdPct`: Number (Default: `175` — distance ratio threshold before inferring missed laps on `onTimerLap()`).
20. `MinReasonablePaceSecPerKm`: Number (Default: `300` → `5:00 min/km`, sanity ceiling preventing GPS spikes from adding phantom laps).
21. `MinLapDebouncePct`: Number (Default: `25` — filters accidental double-LAP presses below `25%` of `LapDistanceMeters` AND below `MinLapDebounceSec`).
22. `MinLapDebounceSec`: Number (Default: `90` — paired with `MinLapDebouncePct`; bypassed when exiting Lap 0).

---

### B. Lap, Distance, Time, Persistence & State Management

1. **Execution Context (`compute(info)` vs. `onUpdate(dc)`):**
   * **All** state updates, rolling pace sampling, countdown timers, `FitContributor` writes, and `Attention.vibrate()` / `Attention.playTone()` calls **must run inside `compute(info)`** (not `onUpdate(dc)`), so alerts and state transitions fire reliably even when the runner temporarily scrolls to another data screen.
   * Guard all `Attention` calls with `Attention has :vibrate` / `Attention has :playTone` checks and `try { ... } catch (e) {}`.

2. **Unified Course-Calculated Distance (Unclamped — Deliberate Correction on LAP):**
   * Track an explicit boolean **`inOffsetSegment`** (initialized to `StartOffsetMeters > 0`, cleared to `false` on the first gate `LAP` press while keeping `completedLaps = 0`).
   * Use one shared `getCalculatedDistanceMeters(info)` helper everywhere (main dashboard, inner progress ring, Time Delta, Transition overlay bottom, and `.FIT` logging):
     * **During Lap 0 (`inOffsetSegment == true`):** `calculatedMeters = rawElapsedDist` (snaps cleanly to `StartOffsetMeters` when the first gate `LAP` clears `inOffsetSegment`).
     * **During Lap `>= 1` (`inOffsetSegment == false`):** `calculatedMeters = StartOffsetMeters + (completedLaps * LapDistanceMeters) + currentLapDist`, where `currentLapDist = max(0.0, rawElapsedDist - lapStartDist)`.
   * **Do NOT clamp `currentLapDist` to `LapDistanceMeters`.** The purpose of course-calculated distance is to visibly snap/correct GPS over-measurement back to the official loop multiple whenever the runner presses `LAP` at the gate.

3. **Time Clocks (`elapsedTime` vs. `timerTime`):**
   * **Time Delta:** Uses `info.elapsedTime` (wall-clock / race time). Formula: `(TargetFinishTimeSec * (calculatedMeters / totalDistanceMeters)) - (info.elapsedTime / 1000.0)`.
   * **Lap Duration & Missed-Lap Sanity Check:** Uses `info.timerTime` (tracked via `lapStartTimerSec` in `compute()`).
   * **Transition Countdown (`1:30` / `3:30`):** Runs **exclusively on `info.elapsedTime`** (fixed wall-clock race time — never paused or extended). **Do NOT use `System.getTimer()`** for `transEndElapsedMs`, because `System.getTimer()` resets on watch reboot/crash whereas `info.elapsedTime` stays aligned with `Application.Storage` persistence.

4. **Smoothed Pace & Early-Race Speed-Creep Visual Cue:**
   * Compute **Smoothed Pace** using a **10–15 s rolling average** (e.g., 12-sample 1 Hz circular buffer of `info.currentSpeed` inside `compute()`).
   * **Low-Speed / Null Guard:** Display **`"--:--"`** whenever speed is `null`, `< 0.5 m/s`, or implied pace exceeds `15:00/km` (prevents divide-by-zero or absurd `"45:00"` readouts when standing still).
   * **Transition Buffer Flush:** Immediately clear/reset the rolling speed buffer when a Transition ends and running resumes, so the 1:30 or 3:30 walk break does not drag down displayed pace in the opening 150–200 m of the next running segment.
   * **Early Speed-Creep Cue (First 67%):** Require **`>= 5` valid speed samples** after startup or post-transition buffer flush before activating (prevents false orange flicker on the first few seconds). When `MaxEffortPaceSecPerKm > 0`, `calculatedMeters <= totalDistanceMeters * 0.67` (first `67 km` of a `100 km` race), and smoothed pace is **faster** than `MaxEffortPaceSecPerKm` (`paceSecPerKm < MaxEffortPaceSecPerKm`) during normal running, tint the `PACE` value digits **`#FF5500`** instead of `#FFFFFF` (quiet visual cue only — no vibration/audio nag).

5. **Primary Trigger (`onTimerLap()`), Cached Inputs, Debounce, Pending-Transition Cancellation & Smart Auto-Correction:**
   * **Connect IQ Callback Constraint:** Because `DataField.onTimerLap()` receives **no `info` parameter**, `compute(info)` must cache `lastElapsedDistance`, `lastTimerTimeMs`, and `lastElapsedTimeMs` on every tick. `onTimerLap()` reads those cached values and guards safely against `null` (e.g., if `LAP` is pressed early before GPS lock).
   * Track `lapStartDist`, `lapStartTimerSec`, `lastLapPressElapsedMs`, `inOffsetSegment`, `watchdogFiredThisLap`, and `postLapAlertTicks`:
   * **Case 1 — Race Already Finished (`completedLaps >= totalLaps`):** Ignore further lap increments (stay in `DONE` state).
   * **Case 2 — Exit Lap 0 (`inOffsetSegment == true`):** Check **`inOffsetSegment`** (NEVER `completedLaps == 0`, which would cause an infinite loop at the end of Lap 1!). Bypass debounce and auto-correction; set `inOffsetSegment = false`, keep `completedLaps = 0` (now running Lap 1), reset `lapStartDist = lastElapsedDistance`, `lapStartTimerSec = lastTimerTimeMs / 1000.0`, `watchdogFiredThisLap = false`, `lastLapPressElapsedMs = lastElapsedTimeMs`, and persist to `Storage`.
   * **Case 3 — Active Transition (`STATE_TRANSITION_A` / `STATE_TRANSITION_B`):** `onTimerLap()` follows normal debounce/ignore rules so an accidental press during a transition never cancels the active countdown (use `Menu2 → Cancel Active Transition` to exit early).
   * **Case 4 — Pending Transition Cancellation via `LAP` (Zero Risk of Extra Lap Count):**
     * While in `STATE_PENDING_TRANSITION` (`"A in 140m"` / `"B in 140m"`), if `LAP` is pressed **inside the debounce window** (`lastLapDist < LapDistanceMeters * (MinLapDebouncePct / 100.0)` AND `lastLapTimeSec < MinLapDebounceSec`):
       * If `< 3 s` since `lastLapPressElapsedMs`: ignore completely (prevents accidental double-click bounce at the gate from cancelling the transition).
       * If `>= 3 s` since `lastLapPressElapsedMs`: **cancel `STATE_PENDING_TRANSITION`**, clear any queued **`postLapAlertTicks = 0`** (so no delayed buzz fires), and return cleanly to `STATE_RUNNING` with **zero lap increment** and **preserving `lapStartDist` / `lapStartTimerSec`**; show a brief confirmation toast (`"Transition\nSkipped"`) for `4 s` with a single short buzz (`150 ms`).
     * If `LAP` is pressed *outside* the debounce window while still in `STATE_PENDING_TRANSITION` (runner ran a full lap without triggering `GateToTableDistanceMeters`), cancel the stale pending state, clear `postLapAlertTicks = 0`, and proceed to normal lap completion below.
   * **Case 5 — Double-Press Debounce (Normal Running):** If `lastLapDist < LapDistanceMeters * (MinLapDebouncePct / 100.0)` AND `lastLapTimeSec < MinLapDebounceSec`, ignore completely (no lap increment, no transition trigger, preserve `lapStartDist`/`lapStartTimerSec`).
   * **Case 6 — Smart Missed-Lap Auto-Correction (Distance + Time Cross-Check):**
     * Compute `offset = 2.0 - (AutoCorrectThresholdPct / 100.0)` (for `175%`, `offset = 0.25`).
     * Compute `inferredLaps = Math.floor((lastLapDist / LapDistanceMeters) + offset).toNumber()`.
     * If `inferredLaps >= 2`, step down while `inferredLaps > 1` and `lastLapTimeSec < inferredLaps * (LapDistanceMeters / 1000.0) * MinReasonablePaceSecPerKm` (prevents GPS spikes from creating phantom laps).
     * Advance `completedLaps += inferredLaps` (entering `DONE` when `completedLaps >= totalLaps`).
     * Reset `lapStartDist = lastElapsedDistance`, `lapStartTimerSec = lastTimerTimeMs / 1000.0`, `watchdogFiredThisLap = false`, `lastLapPressElapsedMs = lastElapsedTimeMs`.
     * If `inferredLaps >= 2`, show toast `"+N Laps\nSynced to Lap X"` for `AlertTimeoutSec` with a confirmation buzz.
     * Trigger a transition (or enter `STATE_PENDING_TRANSITION` if `GateToTableDistanceMeters > 0`) **only if the newly completed `completedLaps` ends a micro-cycle** and `completedLaps < totalLaps` (never retroactively fire an earlier skipped transition). When `FinalHeavyTransitionMode == 1` downgrades B→A, set `activeTransType = TRANS_A` so `STATE_PENDING_TRANSITION` displays **`"A in 140m"` in Cyan `#00FFFF`**.

6. **Missed-Lap Watchdog (Non-Blocking Visual + Haptic Banner):**
   * If `!inOffsetSegment` and `!watchdogFiredThisLap` and `currentLapDist > LapDistanceMeters + MissedLapThresholdMeters` without a `LAP` press (e.g., `> 1,325 m`), set `watchdogFiredThisLap = true` and display a clean, centered non-blocking banner `">1,325m\nMissed Lap?"` for `AlertTimeoutSec` with a double buzz (triggers once per lap).
   * Because the runner does not need touchscreen interaction to recover, the next `LAP` press at the gate automatically syncs `+2` laps via Auto-Correction — or the runner can adjust immediately via the On-Device Settings menu below.

7. **In-Activity Manual Correction & MVP Touch Scope:**
   * **Primary MVP Mechanism (100% Reliable with Touch OFF & in Simulator):** Implement `AppBase.getSettingsView()` returning a `WatchUi.Menu2` + `Menu2InputDelegate` (accessible mid-activity via long-press UP → Activity Settings → Connect IQ Data Field) with three quick actions:
     * **`+1 Lap`**: If `inOffsetSegment == true`, clears `inOffsetSegment = false` and sets `lapStartDist = lastElapsedDistance` (advances Lap 0 → Lap 1). Otherwise increments `completedLaps` by 1 and advances `lapStartDist += LapDistanceMeters`; if the resulting `completedLaps` ends a micro-cycle (`< totalLaps`) and remaining `currentLapDist >= GateToTableDistanceMeters`, launches the active Transition overlay immediately. Resets `watchdogFiredThisLap = false` and persists to `Storage`.
     * **`-1 Lap`**: If `!inOffsetSegment && completedLaps == 0 && StartOffsetMeters > 0`, restores `inOffsetSegment = true`; otherwise decrements `completedLaps` by 1 (floor `0`) and shifts `lapStartDist = max(0.0, lapStartDist - LapDistanceMeters)`. Resets `watchdogFiredThisLap = false` and persists to `Storage`.
     * **`Cancel Active Transition`**: Exits `STATE_TRANSITION_A/B` or `STATE_PENDING_TRANSITION` back to `STATE_RUNNING`, clears `postLapAlertTicks = 0`, flushes the rolling pace buffer, and persists to `Storage`.
   * **Direct Touchscreen (`InputDelegate.onTap()`):** **Deferred out of MVP (Phase 2 optional).** `onTap()` inside wearable Data Fields does not fire in the Connect IQ Simulator and is unreliable when touch is locked/disabled during a 12-hour winter ultra.

8. **State Persistence Across Crash / Reload / "Resume Later" (`Toybox.Application.Storage`):**
   * Persist minimal state dictionary (`completedLaps`, `inOffsetSegment`, `lapStartDist`, `lapStartTimerSec`, `lastLapPressElapsedMs`, `watchdogFiredThisLap`, `state`, `activeTransType`, `transEndElapsedMs`, `activityStartEpoch`) to `Application.Storage` on every `onTimerLap()`, `Menu2` adjustment, and transition state change.
   * On `initialize()` / first `compute(info)`, restore saved state if `info.startTime != null` matches `activityStartEpoch`.
   * Clear persisted state **only** in `onTimerReset()` OR when `info.startTime != null` differs from saved `activityStartEpoch` (**do NOT wipe `Storage` solely because `elapsedTime == 0` during initial view load**, when `info` may not yet be populated).

9. **Custom `.FIT` Data Recording (`Toybox.FitContributor`):**
   * Declare `<iq:uses-permission id="FitContributor"/>` in `manifest.xml`.
   * Create 3 record-level FIT developer fields in `DataField.createField()` and call `setData()` in `compute(info)` **only when `info.timerState == Activity.TIMER_STATE_ON`** (prevents garbage records before Start or while paused):
     1. `course_dist_km` (`DATA_TYPE_FLOAT`, unit `"km"`): unified course-calculated total distance.
     2. `course_lap` (`DATA_TYPE_UINT16`, unit `"lap"`): current in-progress lap number (`0..N`).
     3. `trans_state` (`DATA_TYPE_UINT8`, unit `"state"`): `0 = Run`, `1 = Pending`, `2 = Transition A`, `3 = Transition B`, `4 = Done`.

10. **Pre-Start (`TIMER_STATE_OFF`) & Race Finished (`DONE`) States:**
    * **Pre-Start (`info.timerState == Activity.TIMER_STATE_OFF` and `elapsedTime == 0`):** Render a clean start-line verification screen showing configured parameters so the runner can confirm settings before the gun: e.g., `"READY"`, `"100.0k | 1075m | 93 Laps"`, `"Offset: 25m | G2T: 140m"`, `"A: 1:30 | B: 3:30"`.
    * **Race Finished (`completedLaps >= totalLaps`):** Render `"DONE"` in the top status block, `"Fin"` in the top hexagon, `100%` filled inner orange ring, final `DIST`, and final signed Time Delta.

---

### C. Haptic, Audio & Visual Alert Workflow

* **Pre-Transition Alert (Optional — only when `PreTransitionAlertDistance > 0`; disabled when `GateToTableDistanceMeters > 0`):**
  * When `currentLapDist >= LapDistanceMeters - PreTransitionAlertDistance` on the final lap of a micro-cycle, trigger **2 short chained vibration pulses** (`200 ms ON, 150 ms OFF, 200 ms ON` at 100% duty cycle).
* **Post-LAP Gate Crossing Alert & Pending Transition (when `GateToTableDistanceMeters > 0`):**
  * On `onTimerLap()` completing a micro-cycle (e.g., Lap 5 or Lap 10), wait `PostLapAlertDelayMs` (`1500 ms` — ~2 ticks of 1 Hz `compute()` so it stays separate from the native Garmin LAP buzz), then trigger **2 short chained vibration pulses** (`200 ms ON, 150 ms OFF, 200 ms ON` at 100%).
  * Enter `STATE_PENDING_TRANSITION` (running inside the new lap, e.g., Lap 6 or Lap 11): upper status block displays a solid pill in the upcoming transition color (`#00FFFF` for A, `#CC99FF` for B) with bold black text showing live distance countdown to the table: `"A in 140m"` / `"B in 140m"`.
  * Once `currentLapDist >= GateToTableDistanceMeters`, enter the active Transition Overlay below. *(If `GateToTableDistanceMeters == 0`, launch the Transition Overlay immediately on `onTimerLap()`.)*
* **Active Transition Overlay (AMOLED Dark + Thick Colored Border):**
  * **Start cue:** Single distinct medium confirmation vibration (`500 ms` at 100% duty cycle).
  * **Visual takeover (overrides the solid full-screen fill shown in `example05-transition_B` for AMOLED night vision & 12-hour battery efficiency, while keeping its exact centered typography layout and spacing):**
    * **Background:** True black `#000000` (no rings, no top/bottom badges).
    * **Perimeter border:** Thick solid circular border (`18–20 px` pen width) drawn at radius **`208 - penWidth / 2`** (`~198–199 px` on `416×416`) so the outer half of the stroke never clips against the round bezel, colored **`#00FFFF`** (Transition A) or **`#CC99FF`** (Transition B).
    * **Typography (all bold sans-serif, centered, colored in the active transition color `#00FFFF` for A or `#CC99FF` for B):**
      * **Top (large stacked):** `"A"` / `"Transition"` or `"B"` / `"Transition"`.
      * **Sub-text:** Concise reminder from `TransitionAMsg` (`"Liquid Food"`) or `TransitionBMsg` (`"Solid Food"`).
      * **Middle (extra-large tabular):** Live wall-clock countdown in clean `M:SS` format (`"1:30"` / `"3:30"`, no `"m"` suffix).
      * **Bottom (medium-large):** Unified course-calculated total distance without `"km"` (`"32.42"`).
  * **End cue:** When countdown hits `0:00`, trigger an audio **beep** (`Attention.TONE_ALERT_HI`) **+ 3 short chained vibration pulses** (three `200 ms` pulses with `150 ms` gaps), **flush the rolling pace buffer**, and revert automatically to the main running dashboard.

---

## 3. SCREEN UI LAYOUT & VISUAL SPECIFICATION (416×416 AMOLED, `R = 208 px`)

All running states use a pure black `#000000` background for AMOLED battery efficiency and high contrast in both bright sunlight and post-sunset darkness.

### 3.1 Outer Ring Geometry (Segmented Macro-Cycle Track)
* **Place segments cleanly beside the badges, never tucked behind or clipped by them:**
  * Top opening (hexagon): **`337°–23°` (`±23°`)**.
  * Bottom opening (oval pill): **`163°–197°` (`±17°`)**.
  * *(Compute dynamically once in `onLayout(dc)` from each badge's bounding half-width at ring radius using `arcsin(halfWidth / R_ring)` plus `~2–3°` padding; only recompute if bottom pill width grows for 3-digit lap numbers.)*
* **10-Segment Distribution (5+5) across the remaining `140°` per side:** `5 × 24°` filled arcs with `4 × 5°` black gaps (generalized dynamically for any `LapsPerMicroCycle * MicroCyclesPerMacro` configuration):
  * **Right half (Micro-Cycle A, clockwise top-to-bottom):** `23°–47°`, `52°–76°`, `81°–105°`, `110°–134°`, `139°–163°`.
  * **Left half (Micro-Cycle B, clockwise bottom-to-top):** `197°–221°`, `226°–250°`, `255°–279°`, `284°–308°`, `313°–337°`.
* **Segment Coloring & Proportional Fill Direction:**
  * Completed segments: solid `#00AA00`.
  * Empty upcoming segments: solid `#555555`.
  * Active segment fills **proportionally (`0% → 100%`) and clockwise** using `clamp(currentLapDist / LapDistanceMeters, 0.0, 1.0)`:
    * Regular laps (and any final lap where `currentLap == totalLaps`, even if it lands on a multiple of `LapsPerMicroCycle`): `#00AA00`.
    * Final lap before Transition A (`currentLap < totalLaps`, including a downgraded B→A lap when `FinalHeavyTransitionMode == 1`): `#00FFFF` (fills clockwise along the segment's direction).
    * Final lap before Transition B (`currentLap < totalLaps` and not downgraded/skipped): `#CC99FF` (fills clockwise **upward** from segment 9 toward the top hexagon).
* **Final Partial Macro-Cycle (`"Fin"`, e.g., Laps 91–93):**
  * Show **only the remaining active segments** (e.g., segments 1–3 on the right side in their **normal angular positions**), leaving unused segments (4–10) **hidden** (not drawn / `#000000`) so segment proportions stay visually consistent with the rest of the race.
* **Monkey C Coordinate & Precomputation Note:**
  * All angles above are **clockwise compass degrees** (`0°` = 12 o'clock, `90°` = 3 o'clock, `180°` = 6 o'clock, `270°` = 9 o'clock).
  * **Important:** Monkey C's `dc.drawArc()` uses **counter-clockwise mathematical degrees** (`0°` = 3 o'clock, `90°` = 12 o'clock, `180°` = 9 o'clock, `270°` = 6 o'clock). Convert every angle via:
    ```monkeyc
    var ciqDeg = (90.0 - compassDeg + 360.0) % 360.0;
    ```
    and draw with `Graphics.ARC_CLOCKWISE`. Precompute all segment start/end angles once in `onLayout(dc)` so `onUpdate(dc)` performs zero trigonometry for completed/empty segments.

### 3.2 Badges: Colors, Proportions & Safe Rim Fit
* **Safe rim inset:** Inset both badges `~4–6 px` inside the circular screen boundary (outer flat edge `≤ ~90 px` near `y = 6`) so corners are never clipped by the physical Epix Pro bezel.
* **Top Hexagon (`"0/10"`, `"1/10"`…`"9/10"`, `"Fin"`):**
  * Fill: dark forest green **`#005500`** (visually distinct from `#00AA00` outer segments), bold **`#FFFFFF`** text, `~112–124 × 40–44 px`. Omit the word `"Cycle"`.
* **Bottom Oval Pill (`"0"`, `"1"`…`"93"`):**
  * Compact width — **roughly 60% of the top hexagon's width** (`~64–76 × 32–36 px` for 1–2 digits; auto-widens only for 3-digit lap counts).
  * Fill: solid **`#FF5500`** with bold **`#000000`** text. Displays current in-progress lap number only.

### 3.3 Inner Progress Ring — 360° Contoured Track
* **Thick-over-thin design:** Full `360°` thin `2 px` `#555555` base track overlaid with a thick `6 px` `#FF5500` progress track running clockwise from 12:00 (`0% → 100%` of `TotalDistanceKm`).
* **Contour around both badges:** Where the ring meets the top hexagon and bottom pill, detour smoothly inward along a **flat shelf with rounded corners**, keeping a uniform **`3–4 px` black (`#000000`) separation gap** from each badge so `km 0–6` stays visible and the orange progress line never visually merges with the orange bottom pill around `km 50`.
* **Precomputation & `onUpdate(dc)` Performance Note:**
  * Precompute the contoured track **once in `onLayout(dc)`** as a piecewise path (top-right half-shelf, top-right fillet, right circular arc, bottom-right fillet, bottom flat shelf, bottom-left fillet, left circular arc, top-left fillet, top-left half-shelf) with cumulative arc lengths (or a ~100-point polyline lookup table parameterized by `0.0..1.0`). At 1 Hz on Epix Pro (Gen 2), rendering the precomputed track takes `< 2 ms` — no need to fall back to a plain circle.
  * Prefer a clean flat/butt start alignment at 12:00 where feasible.

### 3.4 Internal Dashboard Typography, Labels & Colors
* **Clean, minimal labels:** Strip `"Cycle"`, `"BPM"`, `"km"`, `"AHEAD"`, and `"BEHIND"`.
* **Upper Status Block (Inclusive Countdown):**
  * Non-transition laps (`"A in 5 Laps"` … `"A in 2 Laps"`, `"B in 5 Laps"` … `"B in 2 Laps"`): plain bold `#FFFFFF` text directly on `#000000` (no pill box).
  * Final lap before transition & Pending Transition (`"A's NEXT"`, `"B's NEXT"`, `"A in 140m"`, `"B in 140m"`): **solid rounded pill** filled `#00FFFF` (A) or `#CC99FF` (B) with bold `#000000` text.
* **Middle Row (Metrics):**
  * Two symmetric columns separated by a thin `1 px` `#555555` vertical divider.
  * Tiny uppercase `#AAAAAA` headers (`"PACE"` left, `"DIST"` right) above large bold values (`"6:18"`, `"22.00"`), no units.
  * `PACE` value color: `#FFFFFF` normally; **`#FF5500`** when early-race speed-creep cue is active (`calculatedMeters <= 67%` of `TotalDistanceKm` and smoothed pace faster than `MaxEffortPaceSecPerKm`).
  * `DIST` value color: `#FFFFFF` (`%.2f` km).
* **Bottom Row (Optional Time Delta & Heart Rate — No Vertical Divider):**
  * **Left — Signed Time Delta** (when `EnableTimeDelta` is ON):
    * Ahead (`> 0`): **`#00FF00`** (`"+04:30"`).
    * Exact on-target (`0`): **`#FFFFFF`** (`"0:00"`, no sign).
    * Behind (`< 0`): **`#FF0000`** (`"-01:45"`).
  * **Right — Solid Heart Icon + HR Number:**
    * Read native sport heart rate zones dynamically via `UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_RUNNING)` (declare `<iq:uses-permission id="UserProfile"/>` in `manifest.xml`).
    * Color **both** the solid heart icon and BPM digits by active HR zone: Z1 `#AAAAAA`, Z2 `#00AAFF`, Z3 `#00FF00`, Z4 `#FF5500`, Z5 `#FF0000`.

### 3.5 Standardized Color Palette (AMOLED + 64-Color Fallback)
* `#000000` background (running & transition screens)
* `#005500` top hexagon fill (`#FFFFFF` text)
* `#00AA00` completed outer segments
* `#555555` empty tracks & middle divider
* `#FF5500` inner progress ring, bottom pill (`#000000` text), HR Z4 & early speed-creep `PACE` tint
* `#00FFFF` Transition A accent (pill fill with `#000000` text; active segment; dark-mode Transition A thick border & text)
* `#CC99FF` Transition B accent (64-color RGB222 fallback: `#AA55FF`; pill fill with `#000000` text; active segment; dark-mode Transition B thick border & text)
* `#AAAAAA` `PACE`/`DIST` headers & HR Z1
* `#00AAFF` HR Z2
* `#00FF00` positive Time Delta & HR Z3
* `#FF0000` negative Time Delta & HR Z5

### 3.6 Reference Mockups & Authoritative Notes
Five visual mockups are located in `examples/` (`examples/example01-lap21.jpeg`, `examples/example02-lap25.jpeg`, `examples/example03-near_to_A.jpeg`, `examples/example04-lap30.jpeg`, `examples/example05-transition_B.jpeg`; keep them outside `resources/` so the Monkey C compiler never bundles them into the `.prg`):
* **`example01-lap21`:** Baseline running state (`3/10`, `21`, `A in 5 Laps`, `6:18 | 22.00`, `+04:30` green, HR Z2 blue `136`, `~22%` inner arc). *Mockup artifact:* segment 1 is drawn `~70–75%` full instead of `44%`; code must fill proportionally.
* **`example02-lap25`:** Final lap before A (`A's NEXT` cyan pill, `0:00` white, HR Z3 green `145`, `~27%` inner arc). *Mockup artifact:* segment 5 is drawn `~80%` instead of `86%`; clockwise downward fill direction is authoritative.
* **`example03-near_to_A`:** Pending Transition A (`26`, segments `1–5` green, `6–10` gray at `0%`, `A in 140m` cyan pill, `26.90`, `+00:05`, HR Z3 green `146`). Runner is still **running** from the gate toward the aid table.
* **`example04-lap30`:** Final lap before B (`B's NEXT` lilac pill, `-01:45` red, HR `152` shown in Z4 orange to illustrate Z4 styling; real code **must** derive zone color dynamically from `UserProfile.getHeartRateZones()`). Segment 10 fills clockwise upward from segment 9.
* **`example05-transition_B`:** Typography, hierarchy, and spacing reference for Transition B (`B / Transition`, `Solid Food`, `3:30`, `32.42`). **Authoritative AMOLED override:** render on a **`#000000` black background** with a **thick `#CC99FF` (or `#00FFFF` for A) outer border** and **bold `#CC99FF` (or `#00FFFF` for A) text/digits** instead of the solid edge-to-edge background fill.
* **Unpictured states:**
  * Transition A uses the identical dark-bordered layout in cyan `#00FFFF` (`A / Transition`, `Liquid Food`, `1:30`, cumulative distance).
  * `"Fin"` replaces `"3/10"` in the top `#005500` hexagon on the final macro-cycle (with only the remaining segments drawn in their normal positions).
  * Pre-Start (`READY`), Race Finished (`DONE`), and Missed Lap / Auto-Correction / Transition Skipped banners follow the same clean centered bold sans-serif aesthetic on `#000000`.

---

## 4. USER STORIES

* **Story 1 — Offset Start & Pre-Start Verification:**
  * On the start line (`~25 m` behind the gate), the Pre-Start screen displays `"READY | 100k | 1075m | 93 Laps | G2T 140m | A:1:30 B:3:30"`. After pressing Start, the screen displays Lap `0`, Cycle `0/10`, and raw distance climbing toward `"0.03"`. At the timing gate, pressing `LAP` clears `inOffsetSegment` (bypassing debounce), snaps total distance to `25.0 m` (rendered as `"0.03"` under `%.2f`), switches to Lap `1`, Cycle `1/10`, and shows `"A in 5 Laps"`. At the end of Lap 1, pressing `LAP` advances cleanly to Lap `2` (never looping back into Lap 0 exit).
* **Story 2 — Post-LAP Alert, Gate-to-Table Countdown & Dark AMOLED Transition Overlay:**
  * During Lap 5, the status pill highlights in Cyan `"A's NEXT"`. Crossing the gate and pressing `LAP` enters Lap 6 (`Cycle 1/10`), waits `~1.5–2 s` (`PostLapAlertDelayMs`), triggers 2 short chained pulses, and displays the Cyan `"A in 140m"` pill. At `140 m`, the watch delivers a `500 ms` buzz and launches the dark-bordered Cyan Transition A overlay (`"A / Transition"`, `"Liquid Food"`, fixed wall-clock countdown from `"1:30"`, bottom distance). At `0:00`, it beeps + vibrates 3 pulses, flushes the rolling pace buffer, and returns to Lap `6` showing `"B in 5 Laps"`.
* **Story 3 — Cancelling a Pending Transition Safely:**
  * At Lap 55, the runner decides to skip the aid table. `10 s` (`~30 m`) after pressing `LAP` at the gate, while `"A in 110m"` is shown, they press `LAP` again. Because the press is `>= 3 s` post-gate and inside the debounce window (`< 25%` distance and `< 90 s`), it cancels the pending transition (`"Transition\nSkipped"`), does **not** increment `completedLaps`, and preserves `lapStartDist`/`lapStartTimerSec`.
* **Story 4 — Missed Lap Recovery (Watchdog, Auto-Correction & `Menu2`):**
  * At hour 8, the runner forgets to press `LAP` at Lap 65. At `1,325 m`, the non-blocking banner `">1,325m\nMissed Lap?"` appears for `10 s` with a double buzz. If they keep running and press `LAP` at Lap 66 (`~2,150 m`, `~14:00`), Auto-Correction verifies distance (`200% >= 175%`) and time (`14:00 >= 10:45` at `5:00/km`), advances `+2` laps (`64 → 66`), displays `"+2 Laps\nSynced to Lap 67"`, and skips retroactive Transition A. Alternatively, they can open the watch's `Menu2` settings and tap `+1 Lap` immediately.
* **Story 5 — Final Macro-Cycle (`Fin`) & Finish Gate (`DONE`):**
  * Completing Lap 90 leaves `3 <= 5` laps. Because `FinalHeavyTransitionMode == 1` (Downgrade B → A), `STATE_PENDING_TRANSITION` displays `"A in 140m"` in Cyan `#00FFFF` and launches Transition A (`1:30`) instead of heavy Transition B. Laps 91–93 display `"Fin"` in the top hexagon with only outer segments `1–3` drawn in their normal right-side positions (segments `4–10` hidden). Pressing `LAP` at Lap 93 enters `DONE` with no transition triggered.

---

## 5. PRE-RACE WATCH SETUP CHECKLIST (CRITICAL FOR EPIX PRO GEN 2)

Create a dedicated copy of the **Run** activity profile (e.g., `"Spartanion 100K"`) with:
1. **Auto Lap: OFF** *(Mandatory — native `1.00 km` Auto Lap triggers `onTimerLap()` at `1,000 m`, causing the manual gate press `75 m` later to be debounced and desynchronizing the field).*
2. **Auto Pause: OFF** *(Prevents accidental pauses while walking/standing at the aid table).*
3. **Structured Workout: NONE** *(Do not run a Garmin workout concurrently if workout steps fire `onTimerLap()`).*
4. **Data Screen:** 1-Field full-screen layout assigned to this Connect IQ Data Field (keep a secondary native screen for Clock / Lap Time if desired — alerts still fire in `compute()`).
5. **Touchscreen:** Recommended **OFF / Locked** during the race (no touch required for MVP).
6. **GPS Satellite Mode:** On a flat 12-hour road race, consider **`All Systems`** or **`Auto Select (SatIQ)`** instead of permanent `Multi-Band` for healthier battery margin over 12 hours.
7. **Test-Run Verification (`getSettingsView()` & Native Lap Banner):** Before race day, verify on your Epix Pro (Gen 2) how to open the Connect IQ Data Field `Menu2` while the timer is running (firmware menu paths can vary; rely on Smart Auto-Correction as primary fail-safe). Also note that Garmin's native Lap Summary banner briefly overlays the screen for a few seconds after pressing `LAP` — another reason `PostLapAlertDelayMs = 1500 ms` keeps the transition double-buzz distinct.
8. **Start-Line Check:** Verify the `READY` pre-start summary matches the officially measured `LapDistanceMeters`, `StartOffsetMeters`, and `GateToTableDistanceMeters`.

---

## 6. WHAT TO DELIVER FIRST

1. **Architectural & SDK Feasibility Review:** Confirm API level (`4.2+` for Epix Pro Gen 2 47mm), `manifest.xml` permissions (`UserProfile`, `FitContributor`), `onLayout(dc)` precomputation strategy for the contoured inner ring and `arcsin`-based outer ring openings, `compute(info)` vs. `onUpdate(dc)` separation, and `Storage` persistence design.
2. **Project Directory Structure:** Complete Connect IQ Monkey C layout (`manifest.xml`, `monkey.jungle`, `resources/properties.xml`, `resources/settings.xml`, `resources/strings.xml`, `source/`, `tests/`).
3. **Clean Monkey C Implementation:** Well-documented modular source code separating the pure state machine (`RaceStateEngine`), geometry/renderer (`RingRenderer` + `MicrocycleView`), `AppBase` (`getSettingsView()` `Menu2` + `onSettingsChanged()` hot-reload), `FitContributor` recorder, rolling pace buffer with transition flush, and `Storage` persistence.
4. **Unit Test Suite (`(:test)` via `Toybox.Test`):** Automated tests covering all 5 user stories, `inOffsetSegment` Lap 0 → Lap 1 → Lap 2 progression (no loop bug), float-safe `ceil` edge cases, double-press debounce, pending-transition `LAP` cancellation (`< 3 s` bounce guard, `>= 3 s` cancel without lap increment + clearing `postLapAlertTicks`), active-transition `LAP` ignore, distance+time cross-checked auto-correction, `FinalHeavyTransitionMode` B→A downgrade (`"A in 140m"` Cyan), `currentLap == totalLaps` green segment guard, pace buffer `>= 5` sample warmup + `"--:--"` guard + 67% speed-creep cutoff, `onSettingsChanged()` validation, and `Storage` reload recovery using `info.elapsedTime`.
