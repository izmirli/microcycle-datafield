import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;

//! Pure, testable state machine implementing all race, transition, debounce,
//! auto-correction, watchdog, pace guardrail, and persistence rules.
class RaceStateEngine {
    // FIT-aligned trans_state values
    public static const STATE_RUNNING = 0;
    public static const STATE_PENDING_TRANSITION = 1;
    public static const STATE_TRANSITION_A = 2;
    public static const STATE_TRANSITION_B = 3;
    public static const STATE_DONE = 4;

    // Transition types
    public static const TRANS_NONE = 0;
    public static const TRANS_A = 1;
    public static const TRANS_B = 2;

    // Alert event codes
    public static const ALERT_PRE_TRANS = 1;
    public static const ALERT_POST_LAP = 2;
    public static const ALERT_TRANS_START = 3;
    public static const ALERT_TRANS_END = 4;
    public static const ALERT_WATCHDOG = 5;
    public static const ALERT_AUTOCORRECT = 6;
    public static const ALERT_TRANS_SKIPPED = 7;

    // Transient banner types
    public static const BANNER_NONE = 0;
    public static const BANNER_MISSED_LAP = 1;
    public static const BANNER_AUTOCORRECT = 2;
    public static const BANNER_TRANS_SKIPPED = 3;

    // Palette constants referenced by status helpers
    public static const COLOR_WHITE = 0xFFFFFF;
    public static const COLOR_GREEN = 0x00FF00;
    public static const COLOR_SEG_GREEN = 0x00AA00;
    public static const COLOR_RED = 0xFF0000;
    public static const COLOR_CYAN = 0x00FFFF;
    public static const COLOR_LILAC = 0xCC99FF;

    public var config as Config;

    // Persistent race state
    public var completedLaps as Number;
    public var inOffsetSegment as Boolean;
    public var lapStartDist as Float;
    public var lapStartTimerSec as Float;
    public var lastLapPressElapsedMs as Number;
    public var watchdogFiredThisLap as Boolean;
    public var preTransAlertFiredThisLap as Boolean;
    public var state as Number;
    public var activeTransType as Number;
    public var transEndElapsedMs as Number;
    public var transStartElapsedMs as Number;
    public var completedTransMs as Number;
    public var transCount as Number;
    public var activityStartEpoch as Number?;

    // Runtime state
    public var postLapAlertTicks as Number;
    public var activityStarted as Boolean;

    // Cached inputs from compute(info) for onTimerLap() & rendering
    public var lastElapsedDistance as Float?;
    public var lastTimerTimeMs as Number?;
    public var lastElapsedTimeMs as Number?;
    public var lastTimerState as Number?;

    // Transient banner state
    public var bannerType as Number;
    public var bannerLine1 as String;
    public var bannerLine2 as String;
    public var bannerEndElapsedMs as Number;

    public var paceBuffer as RollingPaceBuffer;
    public var storageDirty as Boolean;
    public var storageShouldClear as Boolean;
    public var geometryDirty as Boolean;

    private var pendingAlerts as Array<Number>;

    public function initialize(cfg as Config) {
        config = cfg;
        paceBuffer = new RollingPaceBuffer();
        pendingAlerts = [] as Array<Number>;

        completedLaps = 0;
        inOffsetSegment = (cfg.startOffsetMeters > 0.0f);
        lapStartDist = 0.0f;
        lapStartTimerSec = 0.0f;
        lastLapPressElapsedMs = 0;
        watchdogFiredThisLap = false;
        preTransAlertFiredThisLap = false;
        state = STATE_RUNNING;
        activeTransType = TRANS_NONE;
        transEndElapsedMs = 0;
        transStartElapsedMs = 0;
        completedTransMs = 0;
        transCount = 0;
        activityStartEpoch = null;

        postLapAlertTicks = 0;
        activityStarted = false;

        lastElapsedDistance = null;
        lastTimerTimeMs = null;
        lastElapsedTimeMs = null;
        lastTimerState = Activity.TIMER_STATE_OFF;

        bannerType = BANNER_NONE;
        bannerLine1 = "";
        bannerLine2 = "";
        bannerEndElapsedMs = 0;

        storageDirty = false;
        storageShouldClear = false;
        geometryDirty = false;
    }

    public function onTimerReset() as Void {
        completedLaps = 0;
        inOffsetSegment = (config.startOffsetMeters > 0.0f);
        lapStartDist = 0.0f;
        lapStartTimerSec = 0.0f;
        lastLapPressElapsedMs = 0;
        watchdogFiredThisLap = false;
        preTransAlertFiredThisLap = false;
        state = STATE_RUNNING;
        activeTransType = TRANS_NONE;
        transEndElapsedMs = 0;
        transStartElapsedMs = 0;
        completedTransMs = 0;
        transCount = 0;
        activityStartEpoch = null;

        postLapAlertTicks = 0;
        activityStarted = false;

        lastElapsedDistance = null;
        lastTimerTimeMs = null;
        lastElapsedTimeMs = null;
        lastTimerState = Activity.TIMER_STATE_OFF;

        clearBanner();
        paceBuffer.reset();
        pendingAlerts = [] as Array<Number>;
        storageDirty = false;
        storageShouldClear = true;
    }

    public function applySettings(newConfig as Config) as Void {
        var oldLapsPerMicro = config.lapsPerMicroCycle;
        var oldMicrosPerMacro = config.microCyclesPerMacro;
        config = newConfig;

        if (newConfig.lapsPerMicroCycle != oldLapsPerMicro ||
            newConfig.microCyclesPerMacro != oldMicrosPerMacro) {
            geometryDirty = true;
        }

        // Only update inOffsetSegment before the activity actually starts
        if (!activityStarted && completedLaps == 0) {
            inOffsetSegment = (newConfig.startOffsetMeters > 0.0f);
        }
    }

    //! Returns TRANS_NONE, TRANS_A, or TRANS_B for the boundary reached upon completing lapNum.
    public function getTransitionTypeForBoundary(lapNum as Number) as Number {
        if (lapNum <= 0 || lapNum >= config.totalLaps) {
            return TRANS_NONE;
        }
        if ((lapNum % config.lapsPerMicroCycle) != 0) {
            return TRANS_NONE;
        }

        var microIdx = (lapNum / config.lapsPerMicroCycle) - 1;
        var microInMacro = microIdx % config.microCyclesPerMacro;
        var rawType = TRANS_A;
        if (config.microCyclesPerMacro >= 2 && microInMacro == (config.microCyclesPerMacro - 1)) {
            rawType = TRANS_B;
        }

        // End-of-race exception when remaining laps after a heavy Transition B <= LapsPerMicroCycle
        if (rawType == TRANS_B && (config.totalLaps - lapNum) <= config.lapsPerMicroCycle) {
            if (config.finalHeavyTransitionMode == Config.FINAL_MODE_DOWNGRADE_A) {
                return TRANS_A;
            }
            if (config.finalHeavyTransitionMode == Config.FINAL_MODE_SKIP) {
                return TRANS_NONE;
            }
        }
        return rawType;
    }

    public function getTransitionDurationSec(transType as Number) as Number {
        if (transType == TRANS_B) {
            return config.transitionBSec;
        }
        return config.transitionASec;
    }

    //! Unclamped distance elapsed within the current lap.
    public function getCurrentLapDist() as Float {
        var raw = (lastElapsedDistance != null) ? lastElapsedDistance : 0.0f;
        var d = raw - lapStartDist;
        return (d > 0.0f) ? d : 0.0f;
    }

    //! Unified course-calculated total distance in meters (unclamped during laps).
    public function getCalculatedDistanceMeters() as Float {
        if (inOffsetSegment) {
            return (lastElapsedDistance != null && lastElapsedDistance > 0.0f) ? lastElapsedDistance : 0.0f;
        }
        return config.startOffsetMeters + (completedLaps.toFloat() * config.lapDistanceMeters) + getCurrentLapDist();
    }

    public function getCalculatedDistanceKm() as Float {
        return getCalculatedDistanceMeters() / 1000.0f;
    }

    public function getProgressFraction() as Float {
        if (state == STATE_DONE) {
            return 1.0f;
        }
        if (config.totalDistanceMeters <= 0.0f) {
            return 0.0f;
        }
        var f = getCalculatedDistanceMeters() / config.totalDistanceMeters;
        if (f < 0.0f) {
            return 0.0f;
        }
        if (f > 1.0f) {
            return 1.0f;
        }
        return f;
    }

    public function getCurrentLapNumber() as Number {
        if (inOffsetSegment) {
            return 0;
        }
        if (state == STATE_DONE) {
            return config.totalLaps;
        }
        return completedLaps + 1;
    }

    public function isPreStart() as Boolean {
        return (lastTimerState == Activity.TIMER_STATE_OFF &&
                (lastElapsedTimeMs == null || lastElapsedTimeMs == 0) &&
                completedLaps == 0 &&
                !activityStarted);
    }

    public function isInTransition() as Boolean {
        return (state == STATE_TRANSITION_A || state == STATE_TRANSITION_B);
    }

    public function getTransitionRemainingSec() as Number {
        if (!isInTransition()) {
            return 0;
        }
        var nowMs = (lastElapsedTimeMs != null) ? lastElapsedTimeMs : 0;
        var remMs = transEndElapsedMs - nowMs;
        if (remMs <= 0) {
            return 0;
        }
        return Math.ceil(remMs.toFloat() / 1000.0f).toNumber();
    }

    //! Time delta in seconds (positive = ahead, negative = behind). Null if disabled or no elapsed time.
    public function getTimeDeltaSec() as Float? {
        var elapsedMs = lastElapsedTimeMs;
        if (!config.enableTimeDelta || elapsedMs == null) {
            return null;
        }
        var expectedSec = config.targetFinishTimeSec.toFloat() * (getCalculatedDistanceMeters() / config.totalDistanceMeters);
        var actualSec = elapsedMs.toFloat() / 1000.0f;
        return expectedSec - actualSec;
    }

    //! Early-race speed-creep cue: active during first 67% of TotalDistanceKm after >= 5 valid samples.
    public function isSpeedCreepActive() as Boolean {
        if (state != STATE_RUNNING || inOffsetSegment) {
            return false;
        }
        if (config.maxEffortPaceSecPerKm <= 0) {
            return false;
        }
        if (paceBuffer.getSampleCount() < 5) {
            return false;
        }
        if (getCalculatedDistanceMeters() > config.totalDistanceMeters * 0.67f) {
            return false;
        }
        var pace = paceBuffer.getSmoothedPaceSecPerKm();
        if (pace == null) {
            return false;
        }
        return pace < config.maxEffortPaceSecPerKm.toFloat();
    }

    public function getTopHexText() as String {
        if (inOffsetSegment) {
            return "0/" + config.totalMacros.toString();
        }
        if (state == STATE_DONE) {
            return "Fin";
        }
        var curLap = getCurrentLapNumber();
        var macroIdx = ((curLap - 1) / config.lapsPerMacro) + 1;
        if (macroIdx == config.totalMacros && config.isLastMacroPartial) {
            return "Fin";
        }
        return macroIdx.toString() + "/" + config.totalMacros.toString();
    }

    public function isOnFinalPartialMacro() as Boolean {
        if (!config.isLastMacroPartial) {
            return false;
        }
        if (inOffsetSegment) {
            return false;
        }
        if (state == STATE_DONE) {
            return true;
        }
        var curLap = getCurrentLapNumber();
        var macroIdx = ((curLap - 1) / config.lapsPerMacro) + 1;
        return (macroIdx == config.totalMacros);
    }

    //! Number of outer ring segments to render (all macro segments, or only remaining on "Fin").
    public function getVisibleSegmentCount() as Number {
        if (isOnFinalPartialMacro()) {
            return config.totalLaps % config.lapsPerMacro;
        }
        return config.lapsPerMacro;
    }

    //! 0-based active segment index inside current macro (-1 on Lap 0, >= visibleCount when DONE).
    public function getActiveSegmentIndex() as Number {
        if (inOffsetSegment) {
            return -1;
        }
        if (state == STATE_DONE) {
            return getVisibleSegmentCount();
        }
        return (getCurrentLapNumber() - 1) % config.lapsPerMacro;
    }

    public function getActiveSegmentFillFraction() as Float {
        if (inOffsetSegment || state == STATE_DONE) {
            return 0.0f;
        }
        var f = getCurrentLapDist() / config.lapDistanceMeters;
        if (f < 0.0f) {
            return 0.0f;
        }
        if (f > 1.0f) {
            return 1.0f;
        }
        return f;
    }

    public function getActiveSegmentColor() as Number {
        if (inOffsetSegment || state == STATE_DONE) {
            return COLOR_SEG_GREEN;
        }
        var curLap = getCurrentLapNumber();
        if (curLap >= config.totalLaps) {
            return COLOR_SEG_GREEN;
        }
        var boundary = getTransitionTypeForBoundary(curLap);
        if (boundary == TRANS_A) {
            return COLOR_CYAN;
        }
        if (boundary == TRANS_B) {
            return COLOR_LILAC;
        }
        return COLOR_SEG_GREEN;
    }

    public function getUpperStatusInfo() as Dictionary<Symbol, Object> {
        if (state == STATE_DONE) {
            return {
                :text => "DONE",
                :isPill => false,
                :accentColor => COLOR_GREEN
            };
        }

        if (state == STATE_PENDING_TRANSITION) {
            var remMeters = config.gateToTableDistanceMeters - getCurrentLapDist();
            var m = (remMeters > 0.0f) ? Math.ceil(remMeters).toNumber() : 0;
            var label = (activeTransType == TRANS_B) ? "B" : "A";
            var color = (activeTransType == TRANS_B) ? COLOR_LILAC : COLOR_CYAN;
            return {
                :text => label + " in " + m.toString() + "m",
                :isPill => true,
                :accentColor => color
            };
        }

        // Scan forward for next transition boundary strictly before totalLaps
        var startLap = inOffsetSegment ? 1 : getCurrentLapNumber();
        var nextLap = -1;
        var nextType = TRANS_NONE;
        for (var l = startLap; l < config.totalLaps; l++) {
            var t = getTransitionTypeForBoundary(l);
            if (t != TRANS_NONE) {
                nextLap = l;
                nextType = t;
                break;
            }
        }

        if (nextLap == -1) {
            var rem = config.totalLaps - completedLaps;
            if (rem <= 1) {
                return {
                    :text => "FINAL LAP",
                    :isPill => false,
                    :accentColor => COLOR_WHITE
                };
            }
            return {
                :text => "Fin in " + rem.toString() + " Laps",
                :isPill => false,
                :accentColor => COLOR_WHITE
            };
        }

        var transLabel = (nextType == TRANS_B) ? "B" : "A";
        var transColor = (nextType == TRANS_B) ? COLOR_LILAC : COLOR_CYAN;
        var lapsUntil = inOffsetSegment ? nextLap : (nextLap - completedLaps);

        if (lapsUntil == 1 && !inOffsetSegment) {
            return {
                :text => transLabel + "'s NEXT",
                :isPill => true,
                :accentColor => transColor
            };
        }
        return {
            :text => transLabel + " in " + lapsUntil.toString() + " Laps",
            :isPill => false,
            :accentColor => COLOR_WHITE
        };
    }

    public function getPendingDistanceRemainingMeters() as Number {
        var rem = config.gateToTableDistanceMeters - getCurrentLapDist();
        return (rem > 0.0f) ? Math.ceil(rem).toNumber() : 0;
    }

    //! Called once per compute(info) tick (~1 Hz). Returns alert event codes to dispatch.
    public function computeTick(
        elapsedDist as Float?,
        elapsedTimeMs as Number?,
        timerTimeMs as Number?,
        currentSpeed as Float?,
        timerState as Number?,
        startTimeEpoch as Number?
    ) as Array<Number> {
        pendingAlerts = [] as Array<Number>;

        lastElapsedDistance = elapsedDist;
        lastElapsedTimeMs = elapsedTimeMs;
        lastTimerTimeMs = timerTimeMs;
        lastTimerState = timerState;

        if (startTimeEpoch != null && activityStartEpoch == null) {
            activityStartEpoch = startTimeEpoch;
        }

        if ((elapsedTimeMs != null && elapsedTimeMs > 0) ||
            timerState == Activity.TIMER_STATE_ON) {
            activityStarted = true;
        }

        // Sample rolling pace buffer only while timer is actively running
        if (timerState == Activity.TIMER_STATE_ON) {
            paceBuffer.addSample(currentSpeed);
        }

        var rawElapsedMs = (elapsedTimeMs != null) ? elapsedTimeMs : 0;

        // Expire transient banner
        if (bannerType != BANNER_NONE && elapsedTimeMs != null && elapsedTimeMs >= bannerEndElapsedMs) {
            clearBanner();
        }

        // Delayed post-LAP haptic cue (keeps buzz separate from native Garmin LAP buzz)
        if (postLapAlertTicks > 0) {
            postLapAlertTicks -= 1;
            if (postLapAlertTicks == 0 && state == STATE_PENDING_TRANSITION) {
                pendingAlerts.add(ALERT_POST_LAP);
            }
        }

        // Pending transition -> Active transition once GateToTableDistanceMeters is reached
        if (state == STATE_PENDING_TRANSITION) {
            if (getCurrentLapDist() >= config.gateToTableDistanceMeters) {
                enterActiveTransition(activeTransType, rawElapsedMs);
            }
        }

        // Active transition countdown runs strictly on wall-clock info.elapsedTime
        if (state == STATE_TRANSITION_A || state == STATE_TRANSITION_B) {
            if (rawElapsedMs >= transEndElapsedMs) {
                var spanMs = transEndElapsedMs - transStartElapsedMs;
                if (spanMs > 0) {
                    completedTransMs += spanMs;
                }
                state = STATE_RUNNING;
                activeTransType = TRANS_NONE;
                transEndElapsedMs = 0;
                transStartElapsedMs = 0;
                paceBuffer.reset();
                pendingAlerts.add(ALERT_TRANS_END);
                storageDirty = true;
            }
        }

        // Optional pre-transition alert (only when GateToTableDistanceMeters == 0)
        if (state == STATE_RUNNING &&
            !inOffsetSegment &&
            config.gateToTableDistanceMeters <= 0.0f &&
            config.preTransitionAlertDistance > 0 &&
            !preTransAlertFiredThisLap) {
            var curLap = getCurrentLapNumber();
            if (getTransitionTypeForBoundary(curLap) != TRANS_NONE) {
                var alertPoint = config.lapDistanceMeters - config.preTransitionAlertDistance.toFloat();
                if (getCurrentLapDist() >= alertPoint) {
                    preTransAlertFiredThisLap = true;
                    pendingAlerts.add(ALERT_PRE_TRANS);
                }
            }
        }

        // Missed-lap watchdog (non-blocking visual + double buzz, once per lap)
        if (state != STATE_DONE && !inOffsetSegment && !watchdogFiredThisLap) {
            var thresh = config.lapDistanceMeters + config.missedLapThresholdMeters.toFloat();
            if (getCurrentLapDist() > thresh) {
                watchdogFiredThisLap = true;
                var line1 = ">" + formatNumberWithCommas(Math.round(thresh).toNumber()) + "m";
                showBanner(BANNER_MISSED_LAP, line1, "Missed Lap?", config.alertTimeoutSec, rawElapsedMs);
                pendingAlerts.add(ALERT_WATCHDOG);
                storageDirty = true;
            }
        }

        return pendingAlerts;
    }

    //! Handles manual LAP press using cached compute(info) values.
    public function onTimerLap() as Array<Number> {
        pendingAlerts = [] as Array<Number>;

        var rawDist = (lastElapsedDistance != null) ? lastElapsedDistance : 0.0f;
        var rawTimerMs = (lastTimerTimeMs != null) ? lastTimerTimeMs : 0;
        var rawElapsedMs = (lastElapsedTimeMs != null) ? lastElapsedTimeMs : 0;
        var rawTimerSec = rawTimerMs.toFloat() / 1000.0f;

        // Case 1: Race already finished
        if (completedLaps >= config.totalLaps || state == STATE_DONE) {
            return pendingAlerts;
        }

        // Case 2: Exit Lap 0 (start offset segment) - check inOffsetSegment, NEVER completedLaps == 0
        if (inOffsetSegment) {
            inOffsetSegment = false;
            completedLaps = 0;
            lapStartDist = rawDist;
            lapStartTimerSec = rawTimerSec;
            lastLapPressElapsedMs = rawElapsedMs;
            watchdogFiredThisLap = false;
            preTransAlertFiredThisLap = false;
            activityStarted = true;
            storageDirty = true;
            return pendingAlerts;
        }

        // Case 3: Active transition - ignore LAP so accidental presses never cancel countdown
        if (state == STATE_TRANSITION_A || state == STATE_TRANSITION_B) {
            return pendingAlerts;
        }

        var lastLapDist = rawDist - lapStartDist;
        if (lastLapDist < 0.0f) {
            lastLapDist = 0.0f;
        }
        var lastLapTimeSec = rawTimerSec - lapStartTimerSec;
        if (lastLapTimeSec < 0.0f) {
            lastLapTimeSec = 0.0f;
        }

        var minDist = config.lapDistanceMeters * (config.minLapDebouncePct.toFloat() / 100.0f);
        var insideDebounce = (lastLapDist < minDist) && (lastLapTimeSec < config.minLapDebounceSec.toFloat());

        // Case 4: Pending transition cancellation via LAP
        if (state == STATE_PENDING_TRANSITION) {
            if (insideDebounce) {
                var sinceGateMs = rawElapsedMs - lastLapPressElapsedMs;
                if (sinceGateMs < 3000) {
                    // Bounce guard: ignore double-click within 3s of gate press
                    return pendingAlerts;
                }
                // Safe cancellation: zero lap increment, preserve lapStartDist / lapStartTimerSec
                state = STATE_RUNNING;
                activeTransType = TRANS_NONE;
                postLapAlertTicks = 0;
                showBanner(BANNER_TRANS_SKIPPED, "Transition", "Skipped", 4, rawElapsedMs);
                pendingAlerts.add(ALERT_TRANS_SKIPPED);
                storageDirty = true;
                return pendingAlerts;
            }
            // Outside debounce: runner completed a full lap without crossing aid table -> clear stale pending
            state = STATE_RUNNING;
            activeTransType = TRANS_NONE;
            postLapAlertTicks = 0;
        }

        // Case 5: Double-press debounce during normal running
        if (insideDebounce) {
            return pendingAlerts;
        }

        // Case 6: Smart missed-lap auto-correction (distance + time cross-check)
        var offset = 2.0f - (config.autoCorrectThresholdPct.toFloat() / 100.0f);
        var inferredLaps = Math.floor((lastLapDist / config.lapDistanceMeters) + offset).toNumber();
        if (inferredLaps < 1) {
            inferredLaps = 1;
        }
        while (inferredLaps > 1) {
            var minReasonableSec = inferredLaps.toFloat() * (config.lapDistanceMeters / 1000.0f) * config.minReasonablePaceSecPerKm.toFloat();
            if (lastLapTimeSec < minReasonableSec) {
                inferredLaps -= 1;
            } else {
                break;
            }
        }

        completedLaps += inferredLaps;
        lapStartDist = rawDist;
        lapStartTimerSec = rawTimerSec;
        lastLapPressElapsedMs = rawElapsedMs;
        watchdogFiredThisLap = false;
        preTransAlertFiredThisLap = false;
        activityStarted = true;
        storageDirty = true;

        // Finish gate: never trigger transition
        if (completedLaps >= config.totalLaps) {
            state = STATE_DONE;
            activeTransType = TRANS_NONE;
            postLapAlertTicks = 0;
            transEndElapsedMs = 0;
            return pendingAlerts;
        }

        if (inferredLaps >= 2) {
            var line1 = "+" + inferredLaps.toString() + " Laps";
            var line2 = "Synced to Lap " + (completedLaps + 1).toString();
            showBanner(BANNER_AUTOCORRECT, line1, line2, config.alertTimeoutSec, rawElapsedMs);
            pendingAlerts.add(ALERT_AUTOCORRECT);
        }

        // Trigger transition only if the NEWLY completed lap ends a micro-cycle
        var transType = getTransitionTypeForBoundary(completedLaps);
        if (transType != TRANS_NONE) {
            if (config.gateToTableDistanceMeters > 0.0f) {
                state = STATE_PENDING_TRANSITION;
                activeTransType = transType;
                postLapAlertTicks = Math.ceil(config.postLapAlertDelayMs.toFloat() / 1000.0f).toNumber();
                if (postLapAlertTicks < 1) {
                    postLapAlertTicks = 1;
                }
            } else {
                enterActiveTransition(transType, rawElapsedMs);
            }
        }

        return pendingAlerts;
    }

    //! Manual Menu2 action: +1 Lap
    public function manualAddLap() as Array<Number> {
        pendingAlerts = [] as Array<Number>;
        var rawDist = (lastElapsedDistance != null) ? lastElapsedDistance : 0.0f;
        var rawElapsedMs = (lastElapsedTimeMs != null) ? lastElapsedTimeMs : 0;

        if (inOffsetSegment) {
            inOffsetSegment = false;
            lapStartDist = rawDist;
            watchdogFiredThisLap = false;
            preTransAlertFiredThisLap = false;
            activityStarted = true;
            storageDirty = true;
            return pendingAlerts;
        }

        if (completedLaps >= config.totalLaps) {
            state = STATE_DONE;
            return pendingAlerts;
        }

        completedLaps += 1;
        lapStartDist += config.lapDistanceMeters;
        watchdogFiredThisLap = false;
        preTransAlertFiredThisLap = false;
        activityStarted = true;
        storageDirty = true;

        if (completedLaps >= config.totalLaps) {
            state = STATE_DONE;
            activeTransType = TRANS_NONE;
            postLapAlertTicks = 0;
            transEndElapsedMs = 0;
            return pendingAlerts;
        }

        var transType = getTransitionTypeForBoundary(completedLaps);
        if (transType != TRANS_NONE) {
            if (config.gateToTableDistanceMeters <= 0.0f || getCurrentLapDist() >= config.gateToTableDistanceMeters) {
                enterActiveTransition(transType, rawElapsedMs);
            } else {
                state = STATE_PENDING_TRANSITION;
                activeTransType = transType;
                postLapAlertTicks = Math.ceil(config.postLapAlertDelayMs.toFloat() / 1000.0f).toNumber();
            }
        }
        return pendingAlerts;
    }

    //! Manual Menu2 action: -1 Lap
    public function manualSubtractLap() as Void {
        if (!inOffsetSegment && completedLaps == 0 && config.startOffsetMeters > 0.0f) {
            inOffsetSegment = true;
            watchdogFiredThisLap = false;
            preTransAlertFiredThisLap = false;
            storageDirty = true;
            return;
        }

        if (completedLaps > 0) {
            completedLaps -= 1;
            var shifted = lapStartDist - config.lapDistanceMeters;
            lapStartDist = (shifted > 0.0f) ? shifted : 0.0f;
            if (state == STATE_DONE && completedLaps < config.totalLaps) {
                state = STATE_RUNNING;
            }
            watchdogFiredThisLap = false;
            preTransAlertFiredThisLap = false;
            storageDirty = true;
        }
    }

    //! Returns cumulative elapsed active transition time in whole seconds (including any ongoing transition).
    public function getTotalTransSec() as Number {
        var totalMs = completedTransMs;
        var nowMs = lastElapsedTimeMs;
        if (isInTransition() && nowMs != null) {
            var curMs = nowMs - transStartElapsedMs;
            if (curMs > 0) {
                var maxSpan = transEndElapsedMs - transStartElapsedMs;
                if (maxSpan > 0 && curMs > maxSpan) {
                    curMs = maxSpan;
                }
                totalMs += curMs;
            }
        }
        return Math.round(totalMs.toFloat() / 1000.0f).toNumber();
    }

    //! Manual Menu2 action: Cancel Active or Pending Transition
    public function manualCancelTransition() as Void {
        if (state == STATE_TRANSITION_A || state == STATE_TRANSITION_B) {
            var nowMs = lastElapsedTimeMs;
            if (nowMs != null) {
                var elapsedInTrans = nowMs - transStartElapsedMs;
                var maxSpan = transEndElapsedMs - transStartElapsedMs;
                if (elapsedInTrans > 0) {
                    if (maxSpan > 0 && elapsedInTrans > maxSpan) {
                        elapsedInTrans = maxSpan;
                    }
                    completedTransMs += elapsedInTrans;
                }
            }
            state = STATE_RUNNING;
            activeTransType = TRANS_NONE;
            transEndElapsedMs = 0;
            transStartElapsedMs = 0;
            postLapAlertTicks = 0;
            paceBuffer.reset();
            storageDirty = true;
        } else if (state == STATE_PENDING_TRANSITION) {
            state = STATE_RUNNING;
            activeTransType = TRANS_NONE;
            transEndElapsedMs = 0;
            transStartElapsedMs = 0;
            postLapAlertTicks = 0;
            paceBuffer.reset();
            storageDirty = true;
        }
    }

    public function toStorageDict() as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType> {
        return {
            "completedLaps" => completedLaps,
            "inOffsetSegment" => inOffsetSegment,
            "lapStartDist" => lapStartDist,
            "lapStartTimerSec" => lapStartTimerSec,
            "lastLapPressElapsedMs" => lastLapPressElapsedMs,
            "watchdogFiredThisLap" => watchdogFiredThisLap,
            "state" => state,
            "activeTransType" => activeTransType,
            "transEndElapsedMs" => transEndElapsedMs,
            "transStartElapsedMs" => transStartElapsedMs,
            "completedTransMs" => completedTransMs,
            "transCount" => transCount,
            "activityStartEpoch" => activityStartEpoch
        } as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>;
    }

    //! Restores state only if activityStartEpoch matches currentEpoch.
    public function restoreFromStorageDict(
        dict as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>?,
        currentEpoch as Number?
    ) as Boolean {
        if (dict == null || currentEpoch == null) {
            return false;
        }
        var savedEpoch = dict["activityStartEpoch"];
        if (!(savedEpoch instanceof Number) || savedEpoch != currentEpoch) {
            return false;
        }

        activityStartEpoch = currentEpoch;

        var cl = dict["completedLaps"];
        if (cl instanceof Number) { completedLaps = cl; }

        var io = dict["inOffsetSegment"];
        if (io instanceof Boolean) { inOffsetSegment = io; }

        var lsd = dict["lapStartDist"];
        if (lsd instanceof Float) { lapStartDist = lsd; }
        else if (lsd instanceof Number) { lapStartDist = lsd.toFloat(); }

        var lst = dict["lapStartTimerSec"];
        if (lst instanceof Float) { lapStartTimerSec = lst; }
        else if (lst instanceof Number) { lapStartTimerSec = lst.toFloat(); }

        var llp = dict["lastLapPressElapsedMs"];
        if (llp instanceof Number) { lastLapPressElapsedMs = llp; }

        var wf = dict["watchdogFiredThisLap"];
        if (wf instanceof Boolean) { watchdogFiredThisLap = wf; }

        var st = dict["state"];
        if (st instanceof Number) { state = st; }

        var att = dict["activeTransType"];
        if (att instanceof Number) { activeTransType = att; }

        var tee = dict["transEndElapsedMs"];
        if (tee instanceof Number) { transEndElapsedMs = tee; }

        var tse = dict["transStartElapsedMs"];
        if (tse instanceof Number) { transStartElapsedMs = tse; }

        var ctm = dict["completedTransMs"];
        if (ctm instanceof Number) { completedTransMs = ctm; }

        var tc = dict["transCount"];
        if (tc instanceof Number) { transCount = tc; }

        activityStarted = true;
        return true;
    }

    public function clearBanner() as Void {
        bannerType = BANNER_NONE;
        bannerLine1 = "";
        bannerLine2 = "";
        bannerEndElapsedMs = 0;
    }

    private function showBanner(bType as Number, line1 as String, line2 as String, timeoutSec as Number, nowElapsedMs as Number) as Void {
        bannerType = bType;
        bannerLine1 = line1;
        bannerLine2 = line2;
        bannerEndElapsedMs = nowElapsedMs + (timeoutSec * 1000);
    }

    private function enterActiveTransition(transType as Number, nowElapsedMs as Number) as Void {
        var durationSec = getTransitionDurationSec(transType);
        activeTransType = transType;
        state = (transType == TRANS_B) ? STATE_TRANSITION_B : STATE_TRANSITION_A;
        transStartElapsedMs = nowElapsedMs;
        transEndElapsedMs = nowElapsedMs + (durationSec * 1000);
        transCount += 1;
        postLapAlertTicks = 0;
        pendingAlerts.add(ALERT_TRANS_START);
        storageDirty = true;
    }

    //! Formats signed time delta: "+04:30", "0:00", or "-01:45".
    public static function formatTimeDelta(deltaSec as Float?) as String {
        if (deltaSec == null) {
            return "";
        }
        var rounded = Math.round(deltaSec).toNumber();
        if (rounded == 0) {
            return "0:00";
        }
        var sign = (rounded > 0) ? "+" : "-";
        var absSec = (rounded > 0) ? rounded : -rounded;
        var mins = absSec / 60;
        var secs = absSec % 60;
        return sign + mins.format("%02d") + ":" + secs.format("%02d");
    }

    public static function formatCountdown(totalSec as Number) as String {
        var s = (totalSec > 0) ? totalSec : 0;
        var mins = s / 60;
        var secs = s % 60;
        return mins.toString() + ":" + secs.format("%02d");
    }

    public static function formatNumberWithCommas(val as Number) as String {
        var neg = val < 0;
        var s = (neg ? -val : val).toString();
        var len = s.length();
        if (len <= 3) {
            return neg ? ("-" + s) : s;
        }
        var out = "";
        var rem = len % 3;
        if (rem > 0) {
            out = s.substring(0, rem) as String;
            if (rem < len) {
                out = out + ",";
            }
        }
        for (var i = rem; i < len; i += 3) {
            out = out + (s.substring(i, i + 3) as String);
            if (i + 3 < len) {
                out = out + ",";
            }
        }
        return neg ? ("-" + out) : out;
    }
}
