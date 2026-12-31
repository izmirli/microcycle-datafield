import Toybox.Application.Properties;
import Toybox.Lang;
import Toybox.Math;

//! Validated configuration model with safe defaults and derived course metrics.
class Config {
    // FinalHeavyTransitionMode enum
    public static const FINAL_MODE_NORMAL_B = 0;
    public static const FINAL_MODE_DOWNGRADE_A = 1;
    public static const FINAL_MODE_SKIP = 2;

    // 1. Course & Race
    public var totalDistanceKm as Float;
    public var lapDistanceMeters as Float;
    public var startOffsetMeters as Float;
    public var gateToTableDistanceMeters as Float;

    // 2. Cycles & Transitions
    public var lapsPerMicroCycle as Number;
    public var microCyclesPerMacro as Number;
    public var transitionASec as Number;
    public var transitionBSec as Number;
    public var transitionAMsg as String;
    public var transitionBMsg as String;
    public var finalHeavyTransitionMode as Number;

    // 3. Pacing & Guardrails
    public var enableTimeDelta as Boolean;
    public var targetFinishTime as String;
    public var maxEffortPaceSecPerKm as Number;

    // 4. Fail-Safe & Alert Tuning
    public var preTransitionAlertDistance as Number;
    public var postLapAlertDelayMs as Number;
    public var missedLapThresholdMeters as Number;
    public var alertTimeoutSec as Number;
    public var autoCorrectThresholdPct as Number;
    public var minReasonablePaceSecPerKm as Number;
    public var minLapDebouncePct as Number;
    public var minLapDebounceSec as Number;

    // Derived values
    public var totalDistanceMeters as Float;
    public var targetFinishTimeSec as Number;
    public var totalLaps as Number;
    public var lapsPerMacro as Number;
    public var totalMacros as Number;
    public var isLastMacroPartial as Boolean;

    public function initialize() {
        totalDistanceKm = 100.0f;
        lapDistanceMeters = 1075.0f;
        startOffsetMeters = 0.0f;
        gateToTableDistanceMeters = 0.0f;

        lapsPerMicroCycle = 5;
        microCyclesPerMacro = 2;
        transitionASec = 90;
        transitionBSec = 210;
        transitionAMsg = "Liquid Food";
        transitionBMsg = "Solid Food";
        finalHeavyTransitionMode = FINAL_MODE_DOWNGRADE_A;

        enableTimeDelta = true;
        targetFinishTime = "11:15";
        maxEffortPaceSecPerKm = 365;

        preTransitionAlertDistance = 0;
        postLapAlertDelayMs = 1500;
        missedLapThresholdMeters = 250;
        alertTimeoutSec = 10;
        autoCorrectThresholdPct = 175;
        minReasonablePaceSecPerKm = 300;
        minLapDebouncePct = 25;
        minLapDebounceSec = 90;

        totalDistanceMeters = 100000.0f;
        targetFinishTimeSec = 40500;
        totalLaps = 94;
        lapsPerMacro = 10;
        totalMacros = 10;
        isLastMacroPartial = true;

        recomputeDerived();
    }

    public function recomputeDerived() as Void {
        totalDistanceMeters = totalDistanceKm * 1000.0f;
        targetFinishTimeSec = Config.parseTargetTimeSec(targetFinishTime);
        if (targetFinishTimeSec <= 0) {
            targetFinishTime = "11:15";
            targetFinishTimeSec = 40500;
        }

        // Float-safe total laps calculation: subtract 0.5m epsilon before ceil()
        var effectiveMeters = totalDistanceMeters - startOffsetMeters;
        if (effectiveMeters <= 0.0f) {
            totalLaps = 1;
        } else {
            totalLaps = Math.ceil((effectiveMeters - 0.5f) / lapDistanceMeters).toNumber();
            if (totalLaps < 1) {
                totalLaps = 1;
            }
        }

        lapsPerMacro = lapsPerMicroCycle * microCyclesPerMacro;
        if (lapsPerMacro < 1) {
            lapsPerMacro = 1;
        }

        totalMacros = Math.ceil((totalLaps.toFloat() - 0.0001f) / lapsPerMacro.toFloat()).toNumber();
        if (totalMacros < 1) {
            totalMacros = 1;
        }

        isLastMacroPartial = (totalLaps % lapsPerMacro) != 0;
    }

    public static function loadFromProperties() as Config {
        var d = {} as Dictionary;
        var keys = [
            "TotalDistanceKm",
            "LapDistanceMeters",
            "StartOffsetMeters",
            "GateToTableDistanceMeters",
            "LapsPerMicroCycle",
            "MicroCyclesPerMacro",
            "TransitionASec",
            "TransitionBSec",
            "TransitionAMsg",
            "TransitionBMsg",
            "FinalHeavyTransitionMode",
            "EnableTimeDelta",
            "TargetFinishTime",
            "MaxEffortPaceSecPerKm",
            "PreTransitionAlertDistance",
            "PostLapAlertDelayMs",
            "MissedLapThresholdMeters",
            "AlertTimeoutSec",
            "AutoCorrectThresholdPct",
            "MinReasonablePaceSecPerKm",
            "MinLapDebouncePct",
            "MinLapDebounceSec"
        ] as Array<String>;

        for (var i = 0; i < keys.size(); i++) {
            var k = keys[i];
            try {
                d[k] = Properties.getValue(k);
            } catch (e) {
                d[k] = null;
            }
        }
        return Config.fromDict(d);
    }

    public static function fromDict(d as Dictionary) as Config {
        var c = new Config();

        // 1. Course & Race
        var totalKm = readFloat(d, "TotalDistanceKm", 100.0f);
        c.totalDistanceKm = (totalKm > 0.0f) ? totalKm : 100.0f;

        var lapDist = readFloat(d, "LapDistanceMeters", 1075.0f);
        c.lapDistanceMeters = (lapDist > 0.0f) ? lapDist : 1075.0f;

        var offset = readFloat(d, "StartOffsetMeters", 0.0f);
        c.startOffsetMeters = (offset >= 0.0f) ? offset : 0.0f;

        var g2t = readFloat(d, "GateToTableDistanceMeters", 0.0f);
        c.gateToTableDistanceMeters = (g2t >= 0.0f) ? g2t : 0.0f;

        // 2. Cycles & Transitions
        var lpm = readNumber(d, "LapsPerMicroCycle", 5);
        c.lapsPerMicroCycle = (lpm >= 1) ? lpm : 5;

        var mcpm = readNumber(d, "MicroCyclesPerMacro", 2);
        c.microCyclesPerMacro = (mcpm >= 1) ? mcpm : 2;

        var tASec = readNumber(d, "TransitionASec", 90);
        c.transitionASec = (tASec >= 1) ? tASec : 90;

        var tBSec = readNumber(d, "TransitionBSec", 210);
        c.transitionBSec = (tBSec >= 1) ? tBSec : 210;

        var tAMsg = readString(d, "TransitionAMsg", "Liquid Food");
        c.transitionAMsg = (tAMsg.length() > 0) ? tAMsg : "Liquid Food";

        var tBMsg = readString(d, "TransitionBMsg", "Solid Food");
        c.transitionBMsg = (tBMsg.length() > 0) ? tBMsg : "Solid Food";

        var finalMode = readNumber(d, "FinalHeavyTransitionMode", FINAL_MODE_DOWNGRADE_A);
        if (finalMode == FINAL_MODE_NORMAL_B || finalMode == FINAL_MODE_DOWNGRADE_A || finalMode == FINAL_MODE_SKIP) {
            c.finalHeavyTransitionMode = finalMode;
        } else {
            c.finalHeavyTransitionMode = FINAL_MODE_DOWNGRADE_A;
        }

        // 3. Pacing & Guardrails
        c.enableTimeDelta = readBoolean(d, "EnableTimeDelta", true);

        var targetStr = readString(d, "TargetFinishTime", "11:15");
        var parsedSec = Config.parseTargetTimeSec(targetStr);
        if (parsedSec > 0) {
            c.targetFinishTime = targetStr;
        } else {
            c.targetFinishTime = "11:15";
        }

        var maxEffort = readNumber(d, "MaxEffortPaceSecPerKm", 365);
        c.maxEffortPaceSecPerKm = (maxEffort >= 0) ? maxEffort : 365;

        // 4. Fail-Safe & Alert Tuning
        var preAlert = readNumber(d, "PreTransitionAlertDistance", 0);
        c.preTransitionAlertDistance = (preAlert >= 0) ? preAlert : 0;

        c.postLapAlertDelayMs = clampNumber(readNumber(d, "PostLapAlertDelayMs", 1500), 1000, 2000);

        var missedThresh = readNumber(d, "MissedLapThresholdMeters", 250);
        c.missedLapThresholdMeters = (missedThresh >= 0) ? missedThresh : 250;

        c.alertTimeoutSec = clampNumber(readNumber(d, "AlertTimeoutSec", 10), 5, 25);
        c.autoCorrectThresholdPct = clampNumber(readNumber(d, "AutoCorrectThresholdPct", 175), 110, 250);

        var minPace = readNumber(d, "MinReasonablePaceSecPerKm", 300);
        c.minReasonablePaceSecPerKm = (minPace >= 60) ? minPace : 300;

        c.minLapDebouncePct = clampNumber(readNumber(d, "MinLapDebouncePct", 25), 0, 90);

        var minDebSec = readNumber(d, "MinLapDebounceSec", 90);
        c.minLapDebounceSec = (minDebSec >= 0) ? minDebSec : 90;

        c.recomputeDerived();
        return c;
    }

    //! Parses "HH:MM" into seconds. Returns 0 if malformed or out of range.
    public static function parseTargetTimeSec(str as String?) as Number {
        if (str == null) {
            return 0;
        }
        var colonIdx = str.find(":");
        if (colonIdx == null || colonIdx <= 0 || colonIdx >= str.length() - 1) {
            return 0;
        }
        var hourPart = str.substring(0, colonIdx);
        var minPart = str.substring(colonIdx + 1, str.length());
        if (hourPart == null || minPart == null || minPart.length() != 2) {
            return 0;
        }
        if (!isAllDigits(hourPart) || !isAllDigits(minPart)) {
            return 0;
        }
        var hours = hourPart.toNumber();
        var mins = minPart.toNumber();
        if (hours == null || mins == null) {
            return 0;
        }
        if (hours < 0 || mins < 0 || mins > 59) {
            return 0;
        }
        var total = hours * 3600 + mins * 60;
        return (total > 0) ? total : 0;
    }

    private static function isAllDigits(s as String) as Boolean {
        if (s.length() == 0) {
            return false;
        }
        var chars = s.toCharArray();
        for (var i = 0; i < chars.size(); i++) {
            var ch = chars[i];
            if (ch < '0' || ch > '9') {
                return false;
            }
        }
        return true;
    }

    private static function clampNumber(val as Number, lo as Number, hi as Number) as Number {
        if (val < lo) {
            return lo;
        }
        if (val > hi) {
            return hi;
        }
        return val;
    }

    private static function readFloat(d as Dictionary, key as String, fallback as Float) as Float {
        if (!d.hasKey(key)) {
            return fallback;
        }
        var v = d[key];
        if (v instanceof Float) {
            return v;
        }
        if (v instanceof Double) {
            return v.toFloat();
        }
        if (v instanceof Number) {
            return v.toFloat();
        }
        if (v instanceof Long) {
            return v.toFloat();
        }
        return fallback;
    }

    private static function readNumber(d as Dictionary, key as String, fallback as Number) as Number {
        if (!d.hasKey(key)) {
            return fallback;
        }
        var v = d[key];
        if (v instanceof Number) {
            return v;
        }
        if (v instanceof Long) {
            return v.toNumber();
        }
        if (v instanceof Float) {
            return Math.round(v).toNumber();
        }
        if (v instanceof Double) {
            return Math.round(v).toNumber();
        }
        return fallback;
    }

    private static function readBoolean(d as Dictionary, key as String, fallback as Boolean) as Boolean {
        if (!d.hasKey(key)) {
            return fallback;
        }
        var v = d[key];
        if (v instanceof Boolean) {
            return v;
        }
        return fallback;
    }

    private static function readString(d as Dictionary, key as String, fallback as String) as String {
        if (!d.hasKey(key)) {
            return fallback;
        }
        var v = d[key];
        if (v instanceof String) {
            return v;
        }
        return fallback;
    }
}
