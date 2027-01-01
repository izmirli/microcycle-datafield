import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;

//! Helper utilities scoped inside (:test) module so they are stripped from production builds.
(:test)
module TestHelpers {
    function makeSpartanionConfig() as Config {
        return Config.fromDict({
            "TotalDistanceKm" => 100.0f,
            "LapDistanceMeters" => 1075.0f,
            "StartOffsetMeters" => 25.0f,
            "GateToTableDistanceMeters" => 140.0f,
            "LapsPerMicroCycle" => 5,
            "MicroCyclesPerMacro" => 2,
            "TransitionASec" => 90,
            "TransitionBSec" => 210,
            "TransitionAMsg" => "Liquid Food",
            "TransitionBMsg" => "Solid Food",
            "FinalHeavyTransitionMode" => 1,
            "EnableTimeDelta" => true,
            "TargetFinishTime" => "11:15",
            "MaxEffortPaceSecPerKm" => 365,
            "PreTransitionAlertDistance" => 0,
            "PostLapAlertDelayMs" => 1500,
            "MissedLapThresholdMeters" => 250,
            "AlertTimeoutSec" => 10,
            "AutoCorrectThresholdPct" => 175,
            "MinReasonablePaceSecPerKm" => 300,
            "MinLapDebouncePct" => 25,
            "MinLapDebounceSec" => 90
        });
    }

    function hasAlert(alerts as Array<Number>, code as Number) as Boolean {
        for (var i = 0; i < alerts.size(); i++) {
            if (alerts[i] == code) {
                return true;
            }
        }
        return false;
    }
}

//! 1. Float-safe totalLaps & totalMacros calculation.
(:test)
function testFloatSafeTotalLapsAndMacros(logger as Test.Logger) as Boolean {
    var cfg = TestHelpers.makeSpartanionConfig();
    Test.assertEqual(93, cfg.totalLaps);
    Test.assertEqual(10, cfg.totalMacros);
    Test.assertEqual(true, cfg.isLastMacroPartial);

    var exactCfg = Config.fromDict({
        "TotalDistanceKm" => 100.0f,
        "LapDistanceMeters" => 1000.0f,
        "StartOffsetMeters" => 0.0f,
        "LapsPerMicroCycle" => 5,
        "MicroCyclesPerMacro" => 2
    });
    Test.assertEqual(100, exactCfg.totalLaps);
    Test.assertEqual(10, exactCfg.totalMacros);
    Test.assertEqual(false, exactCfg.isLastMacroPartial);
    return true;
}

//! 2. Story 1: Offset Start (inOffsetSegment) Lap 0 -> Lap 1 -> Lap 2 (no loop bug).
(:test)
function testStory1OffsetStartProgression(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    Test.assertEqual(true, eng.inOffsetSegment);
    Test.assertEqual(0, eng.getCurrentLapNumber());
    Test.assertEqual("0/10", eng.getTopHexText());

    // Pre-start state
    eng.computeTick(0.0f, 0, 0, 0.0f, Activity.TIMER_STATE_OFF, 1000);
    Test.assertEqual(true, eng.isPreStart());

    // Running Lap 0 toward the gate
    eng.computeTick(22.0f, 7000, 7000, 3.0f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(false, eng.isPreStart());
    Test.assertEqual(0, eng.getCurrentLapNumber());
    Test.assert(eng.getCalculatedDistanceMeters() > 21.9f && eng.getCalculatedDistanceMeters() < 22.1f);

    // First LAP press exits Lap 0 even inside debounce window
    var a1 = eng.onTimerLap();
    Test.assertEqual(0, a1.size());
    Test.assertEqual(false, eng.inOffsetSegment);
    Test.assertEqual(0, eng.completedLaps);
    Test.assertEqual(1, eng.getCurrentLapNumber());
    Test.assertEqual("1/10", eng.getTopHexText());
    Test.assert(eng.getCalculatedDistanceMeters() > 24.9f && eng.getCalculatedDistanceMeters() < 25.1f);

    var st1 = eng.getUpperStatusInfo();
    Test.assertEqual("A in 5 Laps", st1[:text]);
    Test.assertEqual(false, st1[:isPill]);

    // End of Lap 1: must advance to Lap 2 (NEVER re-enter Lap 0 exit)
    eng.computeTick(1097.0f, 400000, 400000, 2.8f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(false, eng.inOffsetSegment);
    Test.assertEqual(1, eng.completedLaps);
    Test.assertEqual(2, eng.getCurrentLapNumber());
    Test.assertEqual("A in 4 Laps", eng.getUpperStatusInfo()[:text]);
    return true;
}

//! 3. Story 2: Post-LAP Delay, Gate-to-Table Pending, Wall-Clock Transition & Buffer Flush.
(:test)
function testStory2PendingAndTransitionFlow(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    // Fast-forward to running Lap 5
    eng.inOffsetSegment = false;
    eng.completedLaps = 4;
    eng.lapStartDist = 4325.0f;
    eng.lapStartTimerSec = 1600.0f;
    eng.activityStarted = true;

    // Seed pace buffer with >=5 samples
    for (var s = 0; s < 6; s++) {
        eng.computeTick(5300.0f, 1950000 + (s * 1000), 1950000 + (s * 1000), 2.7f, Activity.TIMER_STATE_ON, 1000);
    }
    var st5 = eng.getUpperStatusInfo();
    Test.assertEqual("A's NEXT", st5[:text]);
    Test.assertEqual(true, st5[:isPill]);
    Test.assertEqual(RaceStateEngine.COLOR_CYAN, st5[:accentColor]);

    // Cross gate at end of Lap 5
    eng.computeTick(5400.0f, 2000000, 2000000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(5, eng.completedLaps);
    Test.assertEqual(RaceStateEngine.STATE_PENDING_TRANSITION, eng.state);
    Test.assertEqual(RaceStateEngine.TRANS_A, eng.activeTransType);
    Test.assertEqual(2, eng.postLapAlertTicks); // ceil(1500/1000) = 2
    Test.assertEqual("A in 140m", eng.getUpperStatusInfo()[:text]);

    // Tick 1: no post-LAP buzz yet
    var t1 = eng.computeTick(5410.0f, 2001000, 2001000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(false, TestHelpers.hasAlert(t1, RaceStateEngine.ALERT_POST_LAP));

    // Tick 2: delayed post-LAP buzz fires
    var t2 = eng.computeTick(5420.0f, 2002000, 2002000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(true, TestHelpers.hasAlert(t2, RaceStateEngine.ALERT_POST_LAP));

    // Reach 140m aid table -> enter active Transition A
    var t3 = eng.computeTick(5540.0f, 2050000, 2050000, 2.0f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(true, TestHelpers.hasAlert(t3, RaceStateEngine.ALERT_TRANS_START));
    Test.assertEqual(RaceStateEngine.STATE_TRANSITION_A, eng.state);
    Test.assertEqual(90, eng.getTransitionRemainingSec());

    // Timer paused at aid table -> wall-clock elapsedTime still counts down!
    eng.computeTick(5540.0f, 2095000, 2050000, 0.0f, Activity.TIMER_STATE_PAUSED, 1000);
    Test.assertEqual(45, eng.getTransitionRemainingSec());

    // Hit 0:00 -> exit Transition A, alert + flush rolling pace buffer
    var tEnd = eng.computeTick(5540.0f, 2140000, 2050000, 0.0f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(true, TestHelpers.hasAlert(tEnd, RaceStateEngine.ALERT_TRANS_END));
    Test.assertEqual(RaceStateEngine.STATE_RUNNING, eng.state);
    Test.assertEqual(0, eng.paceBuffer.getSampleCount());
    Test.assertEqual("B in 5 Laps", eng.getUpperStatusInfo()[:text]);
    return true;
}

//! 4. Story 3: Pending Transition LAP Cancel (<3s bounce guard, >=3s cancel + zero postLapAlertTicks).
(:test)
function testStory3PendingTransitionCancel(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    eng.inOffsetSegment = false;
    eng.completedLaps = 4;
    eng.lapStartDist = 4325.0f;
    eng.lapStartTimerSec = 1600.0f;
    eng.activityStarted = true;

    // Cross gate at Lap 5
    eng.computeTick(5400.0f, 2000000, 2000000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(RaceStateEngine.STATE_PENDING_TRANSITION, eng.state);
    Test.assertEqual(5, eng.completedLaps);
    var savedStartDist = eng.lapStartDist;
    var savedStartTimer = eng.lapStartTimerSec;

    // Bounce press at 1.5s post-gate -> ignored completely
    eng.computeTick(5405.0f, 2001500, 2001500, 2.7f, Activity.TIMER_STATE_ON, 1000);
    var bounce = eng.onTimerLap();
    Test.assertEqual(0, bounce.size());
    Test.assertEqual(RaceStateEngine.STATE_PENDING_TRANSITION, eng.state);

    // Cancel press at 10s post-gate inside debounce window (<25% dist and <90s)
    eng.computeTick(5430.0f, 2010000, 2010000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    var cancel = eng.onTimerLap();
    Test.assertEqual(true, TestHelpers.hasAlert(cancel, RaceStateEngine.ALERT_TRANS_SKIPPED));
    Test.assertEqual(RaceStateEngine.STATE_RUNNING, eng.state);
    Test.assertEqual(0, eng.postLapAlertTicks);
    Test.assertEqual(5, eng.completedLaps); // zero lap increment
    Test.assert(eng.lapStartDist == savedStartDist);
    Test.assert(eng.lapStartTimerSec == savedStartTimer);
    Test.assertEqual(RaceStateEngine.BANNER_TRANS_SKIPPED, eng.bannerType);
    Test.assertEqual("Transition", eng.bannerLine1);
    Test.assertEqual("Skipped", eng.bannerLine2);

    // Ensure no delayed post-LAP buzz fires on subsequent ticks
    var after1 = eng.computeTick(5433.0f, 2011000, 2011000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    var after2 = eng.computeTick(5436.0f, 2012000, 2012000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(false, TestHelpers.hasAlert(after1, RaceStateEngine.ALERT_POST_LAP));
    Test.assertEqual(false, TestHelpers.hasAlert(after2, RaceStateEngine.ALERT_POST_LAP));

    // Banner expires after 4s
    eng.computeTick(5442.0f, 2014000, 2014000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(RaceStateEngine.BANNER_NONE, eng.bannerType);

    // Outside debounce window while still pending (< 140m G2T, >= 90s): stale pending state clears and completes lap normally
    eng.state = RaceStateEngine.STATE_PENDING_TRANSITION;
    eng.activeTransType = RaceStateEngine.TRANS_A;
    eng.postLapAlertTicks = 2;
    eng.computeTick(5500.0f, 2120000, 2120000, 2.7f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(6, eng.completedLaps);
    Test.assertEqual(RaceStateEngine.STATE_RUNNING, eng.state);
    Test.assertEqual(0, eng.postLapAlertTicks);
    return true;
}

//! 5. Active Transition LAP press is ignored.
(:test)
function testActiveTransitionLapIgnored(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    eng.inOffsetSegment = false;
    eng.completedLaps = 5;
    eng.state = RaceStateEngine.STATE_TRANSITION_A;
    eng.activeTransType = RaceStateEngine.TRANS_A;
    eng.transEndElapsedMs = 2090000;
    eng.activityStarted = true;

    eng.computeTick(5540.0f, 2020000, 2020000, 0.0f, Activity.TIMER_STATE_ON, 1000);
    var res = eng.onTimerLap();
    Test.assertEqual(0, res.size());
    Test.assertEqual(RaceStateEngine.STATE_TRANSITION_A, eng.state);
    Test.assertEqual(5, eng.completedLaps);
    Test.assertEqual(70, eng.getTransitionRemainingSec());
    return true;
}

//! 6. Double-press debounce during normal running.
(:test)
function testNormalRunningDebounce(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    eng.inOffsetSegment = false;
    eng.completedLaps = 2;
    eng.lapStartDist = 2175.0f;
    eng.lapStartTimerSec = 800.0f;
    eng.activityStarted = true;

    // Below both 25% (~268.75m) and 90s -> ignored
    eng.computeTick(2275.0f, 840000, 840000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(2, eng.completedLaps);

    // Above 90s (even if short distance) -> accepted
    eng.computeTick(2275.0f, 895000, 895000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(3, eng.completedLaps);
    return true;
}

//! 7. Story 4: Missed-lap watchdog + distance & time cross-checked auto-correction.
(:test)
function testStory4WatchdogAndAutoCorrection(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    eng.inOffsetSegment = false;
    eng.completedLaps = 64;
    eng.lapStartDist = 68825.0f;
    eng.lapStartTimerSec = 28000.0f;
    eng.activityStarted = true;

    // Exceed 1075 + 250 = 1325m -> watchdog fires ONCE
    var w1 = eng.computeTick(70155.0f, 28500000, 28500000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(true, TestHelpers.hasAlert(w1, RaceStateEngine.ALERT_WATCHDOG));
    Test.assertEqual(RaceStateEngine.BANNER_MISSED_LAP, eng.bannerType);
    Test.assertEqual(">1,325m", eng.bannerLine1);
    Test.assertEqual("Missed Lap?", eng.bannerLine2);

    var w2 = eng.computeTick(70200.0f, 28520000, 28520000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(false, TestHelpers.hasAlert(w2, RaceStateEngine.ALERT_WATCHDOG));

    // Press LAP at ~2150m (200% >= 175%) with 14:00 (840s >= 645s min) -> +2 laps (64 -> 66), skip retroactive Trans A
    eng.computeTick(70975.0f, 28840000, 28840000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    var ac = eng.onTimerLap();
    Test.assertEqual(true, TestHelpers.hasAlert(ac, RaceStateEngine.ALERT_AUTOCORRECT));
    Test.assertEqual(66, eng.completedLaps);
    Test.assertEqual(RaceStateEngine.STATE_RUNNING, eng.state); // no retroactive Trans A at lap 65
    Test.assertEqual("+2 Laps", eng.bannerLine1);
    Test.assertEqual("Synced to Lap 67", eng.bannerLine2);

    // GPS spike check: ~2150m in 4:00 (240s < 645s min at 5:00/km) -> step down to +1 lap
    eng.lapStartDist = 70975.0f;
    eng.lapStartTimerSec = 28840.0f;
    eng.computeTick(73125.0f, 29080000, 29080000, 9.0f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(67, eng.completedLaps);
    return true;
}

//! 8. Story 5: FinalHeavyTransitionMode (0/1/2), "Fin" partial macro, DONE, and exact-multiple finish guard.
(:test)
function testStory5FinalMacroAndModes(logger as Test.Logger) as Boolean {
    // Mode 1: Downgrade B -> A at Lap 90 of 93
    var eng1 = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    Test.assertEqual(RaceStateEngine.TRANS_A, eng1.getTransitionTypeForBoundary(90));
    eng1.inOffsetSegment = false;
    eng1.completedLaps = 89;
    eng1.lapStartDist = 95700.0f;
    eng1.lapStartTimerSec = 38000.0f;
    eng1.activityStarted = true;
    eng1.computeTick(96775.0f, 38400000, 38400000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    eng1.onTimerLap();
    Test.assertEqual(RaceStateEngine.STATE_PENDING_TRANSITION, eng1.state);
    Test.assertEqual(RaceStateEngine.TRANS_A, eng1.activeTransType);
    Test.assertEqual("A in 140m", eng1.getUpperStatusInfo()[:text]);
    Test.assertEqual(RaceStateEngine.COLOR_CYAN, eng1.getUpperStatusInfo()[:accentColor]);
    Test.assertEqual("Fin", eng1.getTopHexText());
    Test.assertEqual(3, eng1.getVisibleSegmentCount());

    // Complete Lap 93 -> DONE with no transition
    eng1.state = RaceStateEngine.STATE_RUNNING;
    eng1.completedLaps = 92;
    eng1.lapStartDist = 98925.0f;
    eng1.lapStartTimerSec = 39600.0f;
    eng1.computeTick(100000.0f, 40000000, 40000000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(RaceStateEngine.COLOR_SEG_GREEN, eng1.getActiveSegmentColor());
    eng1.onTimerLap();
    Test.assertEqual(RaceStateEngine.STATE_DONE, eng1.state);
    Test.assertEqual("DONE", eng1.getUpperStatusInfo()[:text]);
    Test.assertEqual("Fin", eng1.getTopHexText());

    // Mode 0: Normal B
    var cfg0 = TestHelpers.makeSpartanionConfig();
    cfg0.finalHeavyTransitionMode = Config.FINAL_MODE_NORMAL_B;
    var eng0 = new RaceStateEngine(cfg0);
    Test.assertEqual(RaceStateEngine.TRANS_B, eng0.getTransitionTypeForBoundary(90));

    // Mode 2: Skip Completely
    var cfg2 = TestHelpers.makeSpartanionConfig();
    cfg2.finalHeavyTransitionMode = Config.FINAL_MODE_SKIP;
    var eng2 = new RaceStateEngine(cfg2);
    Test.assertEqual(RaceStateEngine.TRANS_NONE, eng2.getTransitionTypeForBoundary(90));

    // Exact multiple finish guard: 10 laps with 5 per micro -> Lap 10 has NO transition (green segment)
    var cfgExact = Config.fromDict({
        "TotalDistanceKm" => 10.0f,
        "LapDistanceMeters" => 1000.0f,
        "StartOffsetMeters" => 0.0f,
        "LapsPerMicroCycle" => 5,
        "MicroCyclesPerMacro" => 2
    });
    var engExact = new RaceStateEngine(cfgExact);
    Test.assertEqual(RaceStateEngine.TRANS_NONE, engExact.getTransitionTypeForBoundary(10));
    engExact.completedLaps = 9;
    Test.assertEqual(RaceStateEngine.COLOR_SEG_GREEN, engExact.getActiveSegmentColor());
    return true;
}

//! 9. Rolling pace buffer warmup, "--:--" guard, and 67% early speed-creep cutoff.
(:test)
function testPaceBufferAndSpeedCreep(logger as Test.Logger) as Boolean {
    var buf = new RollingPaceBuffer();
    Test.assertEqual("--:--", RollingPaceBuffer.formatPace(buf.getSmoothedPaceSecPerKm()));

    // Low speed guard (< 0.5 m/s)
    buf.addSample(0.3f);
    Test.assert(buf.getSmoothedPaceSecPerKm() == null);
    Test.assertEqual("--:--", RollingPaceBuffer.formatPace(null));

    // > 15:00/km guard (1.0 m/s = 16:40/km)
    buf.reset();
    buf.addSample(1.0f);
    Test.assert(buf.getSmoothedPaceSecPerKm() == null);

    // Speed-creep: requires >= 5 valid samples and <= 67% distance
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    eng.inOffsetSegment = false;
    eng.completedLaps = 20;
    eng.lapStartDist = 21525.0f;
    eng.activityStarted = true;

    // 4 samples at 3.0 m/s (5:33/km < 6:05/km) -> NOT active yet
    for (var i = 0; i < 4; i++) {
        eng.computeTick(21600.0f, 8000000 + (i * 1000), 8000000 + (i * 1000), 3.0f, Activity.TIMER_STATE_ON, 1000);
    }
    Test.assertEqual(false, eng.isSpeedCreepActive());

    // 5th sample -> active!
    eng.computeTick(21603.0f, 8005000, 8005000, 3.0f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(true, eng.isSpeedCreepActive());

    // Beyond 67% of 100km -> OFF
    eng.completedLaps = 63; // 63 * 1075 + 25 = 67750m > 67000m
    eng.lapStartDist = 67750.0f;
    eng.computeTick(67760.0f, 25000000, 25000000, 3.0f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(false, eng.isSpeedCreepActive());
    return true;
}

//! 10. Settings validation & hot-reload preserving completedLaps and active state.
(:test)
function testSettingsValidationAndHotReload(logger as Test.Logger) as Boolean {
    var bad = Config.fromDict({
        "TotalDistanceKm" => -5.0f,
        "LapDistanceMeters" => 0.0f,
        "LapsPerMicroCycle" => -2,
        "MicroCyclesPerMacro" => 0,
        "TargetFinishTime" => "99:99",
        "FinalHeavyTransitionMode" => 9,
        "PostLapAlertDelayMs" => 500,
        "AlertTimeoutSec" => 99
    });
    Test.assertEqual(100.0f, bad.totalDistanceKm);
    Test.assertEqual(1075.0f, bad.lapDistanceMeters);
    Test.assertEqual(5, bad.lapsPerMicroCycle);
    Test.assertEqual(2, bad.microCyclesPerMacro);
    Test.assertEqual("11:15", bad.targetFinishTime);
    Test.assertEqual(40500, bad.targetFinishTimeSec);
    Test.assertEqual(Config.FINAL_MODE_DOWNGRADE_A, bad.finalHeavyTransitionMode);
    Test.assertEqual(1000, bad.postLapAlertDelayMs);
    Test.assertEqual(25, bad.alertTimeoutSec);

    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    eng.inOffsetSegment = false;
    eng.completedLaps = 12;
    eng.state = RaceStateEngine.STATE_TRANSITION_A;
    eng.activityStarted = true;

    var updated = TestHelpers.makeSpartanionConfig();
    updated.lapsPerMicroCycle = 4;
    updated.recomputeDerived();
    eng.applySettings(updated);
    Test.assertEqual(12, eng.completedLaps);
    Test.assertEqual(RaceStateEngine.STATE_TRANSITION_A, eng.state);
    Test.assertEqual(true, eng.geometryDirty);
    return true;
}

//! 11. Storage serialization & epoch-matched recovery.
(:test)
function testStoragePersistenceAndRecovery(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    eng.inOffsetSegment = false;
    eng.completedLaps = 30;
    eng.lapStartDist = 32275.0f;
    eng.lapStartTimerSec = 12000.0f;
    eng.state = RaceStateEngine.STATE_TRANSITION_B;
    eng.activeTransType = RaceStateEngine.TRANS_B;
    eng.transEndElapsedMs = 12210000;
    eng.activityStartEpoch = 1700000000;

    var dict = eng.toStorageDict();

    // Matching epoch restores cleanly
    var restored = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    Test.assertEqual(true, restored.restoreFromStorageDict(dict, 1700000000));
    Test.assertEqual(30, restored.completedLaps);
    Test.assertEqual(false, restored.inOffsetSegment);
    Test.assertEqual(RaceStateEngine.STATE_TRANSITION_B, restored.state);
    Test.assertEqual(12210000, restored.transEndElapsedMs);

    // Mismatched epoch rejected
    var wrong = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    Test.assertEqual(false, wrong.restoreFromStorageDict(dict, 1700009999));
    Test.assertEqual(0, wrong.completedLaps);

    // Null epoch does NOT falsely restore or mutate
    var nullEpoch = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    Test.assertEqual(false, nullEpoch.restoreFromStorageDict(dict, null));
    Test.assertEqual(true, nullEpoch.inOffsetSegment);
    return true;
}

//! 12. Manual Menu2 actions (+1 Lap, -1 Lap, Cancel Active Transition).
(:test)
function testManualMenuActions(logger as Test.Logger) as Boolean {
    var eng = new RaceStateEngine(TestHelpers.makeSpartanionConfig());
    Test.assertEqual(true, eng.inOffsetSegment);

    // +1 Lap exits Lap 0
    eng.computeTick(25.0f, 10000, 10000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    eng.manualAddLap();
    Test.assertEqual(false, eng.inOffsetSegment);
    Test.assertEqual(0, eng.completedLaps);

    // -1 Lap restores Lap 0
    eng.manualSubtractLap();
    Test.assertEqual(true, eng.inOffsetSegment);

    // +1 Lap across boundary when past G2T launches active transition immediately
    eng.inOffsetSegment = false;
    eng.completedLaps = 4;
    eng.lapStartDist = 4325.0f;
    eng.computeTick(5550.0f, 2000000, 2000000, 2.5f, Activity.TIMER_STATE_ON, 1000);
    var alerts = eng.manualAddLap();
    Test.assertEqual(5, eng.completedLaps);
    Test.assertEqual(RaceStateEngine.STATE_TRANSITION_A, eng.state);
    Test.assertEqual(true, TestHelpers.hasAlert(alerts, RaceStateEngine.ALERT_TRANS_START));

    // Cancel Active Transition exits cleanly and flushes pace buffer
    eng.paceBuffer.addSample(2.5f);
    eng.manualCancelTransition();
    Test.assertEqual(RaceStateEngine.STATE_RUNNING, eng.state);
    Test.assertEqual(0, eng.postLapAlertTicks);
    Test.assertEqual(0, eng.paceBuffer.getSampleCount());

    // Step back from DONE via -1 Lap
    eng.completedLaps = 93;
    eng.state = RaceStateEngine.STATE_DONE;
    eng.manualSubtractLap();
    Test.assertEqual(92, eng.completedLaps);
    Test.assertEqual(RaceStateEngine.STATE_RUNNING, eng.state);
    return true;
}

//! 13. Formatting helpers (Time Delta, Countdown, Commas).
(:test)
function testFormattingHelpers(logger as Test.Logger) as Boolean {
    Test.assertEqual("+04:30", RaceStateEngine.formatTimeDelta(270.0f));
    Test.assertEqual("0:00", RaceStateEngine.formatTimeDelta(0.2f));
    Test.assertEqual("0:00", RaceStateEngine.formatTimeDelta(-0.2f));
    Test.assertEqual("-01:45", RaceStateEngine.formatTimeDelta(-105.0f));
    Test.assertEqual("1:30", RaceStateEngine.formatCountdown(90));
    Test.assertEqual("3:30", RaceStateEngine.formatCountdown(210));
    Test.assertEqual("1,325", RaceStateEngine.formatNumberWithCommas(1325));
    return true;
}

//! 14. Session-level transition summary counters (total_trans_sec, trans_count) & persistence.
(:test)
function testSessionTransitionSummaryCounters(logger as Test.Logger) as Boolean {
    var cfg = Config.fromDict({
        "TotalDistanceKm" => 50.46f,
        "LapDistanceMeters" => 1740.0f,
        "StartOffsetMeters" => 0.0f,
        "GateToTableDistanceMeters" => 0.0f,
        "LapsPerMicroCycle" => 3,
        "MicroCyclesPerMacro" => 2,
        "TransitionASec" => 90,
        "TransitionBSec" => 210,
        "FinalHeavyTransitionMode" => 1,
        "TargetFinishTime" => "5:40"
    });
    Test.assertEqual(29, cfg.totalLaps);

    var eng = new RaceStateEngine(cfg);
    Test.assertEqual(0, eng.transCount);
    Test.assertEqual(0, eng.getTotalTransSec());

    // Enter Transition A at Lap 3 (90s)
    eng.completedLaps = 2;
    eng.lapStartDist = 3480.0f;
    eng.lapStartTimerSec = 1200.0f;
    eng.activityStarted = true;
    eng.computeTick(5220.0f, 1800000, 1800000, 2.8f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(RaceStateEngine.STATE_TRANSITION_A, eng.state);
    Test.assertEqual(1, eng.transCount);

    // Mid-transition (45s elapsed)
    eng.computeTick(5280.0f, 1845000, 1845000, 1.3f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(45, eng.getTotalTransSec());

    // Complete Transition A (90s)
    eng.computeTick(5340.0f, 1890000, 1890000, 1.3f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(RaceStateEngine.STATE_RUNNING, eng.state);
    Test.assertEqual(90, eng.getTotalTransSec());
    Test.assertEqual(1, eng.transCount);

    // Enter Transition B at Lap 6 (210s) and verify storage round-trip
    eng.completedLaps = 5;
    eng.lapStartDist = 8700.0f;
    eng.lapStartTimerSec = 3100.0f;
    eng.computeTick(10440.0f, 3700000, 3700000, 2.8f, Activity.TIMER_STATE_ON, 1000);
    eng.onTimerLap();
    Test.assertEqual(RaceStateEngine.STATE_TRANSITION_B, eng.state);
    Test.assertEqual(2, eng.transCount);

    var saved = eng.toStorageDict();
    var restored = new RaceStateEngine(cfg);
    Test.assertEqual(true, restored.restoreFromStorageDict(saved, 1000));
    Test.assertEqual(2, restored.transCount);
    restored.computeTick(10600.0f, 3910000, 3910000, 1.3f, Activity.TIMER_STATE_ON, 1000);
    Test.assertEqual(300, restored.getTotalTransSec()); // 90s A + 210s B = 300s

    // Early cancel accumulates only elapsed transition time
    restored.completedLaps = 8;
    restored.lapStartDist = 13920.0f;
    restored.lapStartTimerSec = 5100.0f;
    restored.computeTick(15660.0f, 5700000, 5700000, 2.8f, Activity.TIMER_STATE_ON, 1000);
    restored.onTimerLap(); // Transition A (3rd)
    restored.computeTick(15700.0f, 5730000, 5730000, 1.3f, Activity.TIMER_STATE_ON, 1000); // 30s elapsed
    restored.manualCancelTransition();
    Test.assertEqual(3, restored.transCount);
    Test.assertEqual(330, restored.getTotalTransSec()); // 300 + 30
    return true;
}
