import Toybox.Activity;
import Toybox.Application.Storage;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! Main Connect IQ Data Field view. Strict separation:
//!   - compute(info) drives all state updates, alerts, FIT logging, and Storage persistence
//!   - onUpdate(dc) performs fast, allocation-light rendering using precomputed geometry
class MicrocycleView extends WatchUi.DataField {
    public static const STORAGE_KEY = "mc_state_v1";

    private var engine as RaceStateEngine;
    private var renderer as RingRenderer;
    private var fitRecorder as FitRecorder;
    private var hrZones as Array<Number>?;
    private var hrZoneRefreshTicks as Number;
    private var currentHr as Number?;
    private var storageChecked as Boolean;

    public function initialize(sharedEngine as RaceStateEngine) {
        WatchUi.DataField.initialize();
        engine = sharedEngine;
        renderer = new RingRenderer();
        fitRecorder = new FitRecorder(self);
        hrZones = null;
        hrZoneRefreshTicks = 0;
        currentHr = null;
        storageChecked = false;

        loadHrZones();
    }

    private function loadHrZones() as Void {
        try {
            if (UserProfile has :getHeartRateZones) {
                var running = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_RUNNING);
                if (running != null && running.size() >= 6 && running[5] < 250) {
                    hrZones = running;
                    return;
                }
                // Fallback to generic zones (Simulator leaves Running at 255 max HR placeholder)
                var generic = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_GENERIC);
                if (generic != null && generic.size() >= 6 && generic[5] < 250) {
                    hrZones = generic;
                    return;
                }
            }
        } catch (e) {
            hrZones = null;
        }
    }

    private function getHrColor(hr as Number?) as Number {
        if (hr == null || hr <= 0) {
            return RingRenderer.C_HR_Z1;
        }
        var z = hrZones;
        if (z == null || z.size() < 6) {
            // Safe fallback thresholds if UserProfile zones are unavailable
            if (hr <= 125) { return RingRenderer.C_HR_Z1; }
            if (hr <= 142) { return RingRenderer.C_HR_Z2; }
            if (hr <= 158) { return RingRenderer.C_HR_Z3; }
            if (hr <= 172) { return RingRenderer.C_HR_Z4; }
            return RingRenderer.C_HR_Z5;
        }
        if (hr <= z[1]) { return RingRenderer.C_HR_Z1; }
        if (hr <= z[2]) { return RingRenderer.C_HR_Z2; }
        if (hr <= z[3]) { return RingRenderer.C_HR_Z3; }
        if (hr <= z[4]) { return RingRenderer.C_HR_Z4; }
        return RingRenderer.C_HR_Z5;
    }

    public function onLayout(dc as Graphics.Dc) as Void {
        loadHrZones();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var pillW = renderer.computePillWidthForText(dc, engine.getCurrentLapNumber().toString());
        renderer.precomputeLayout(
            dc,
            w,
            h,
            engine.config.lapsPerMicroCycle,
            engine.config.microCyclesPerMacro,
            pillW
        );
        engine.geometryDirty = false;
    }

    public function compute(info as Activity.Info) as Void {
        // Restore persisted state once startTime is known (never wipe when info.startTime == null)
        var startEpoch = null as Number?;
        var st = info.startTime;
        if (st != null) {
            startEpoch = st.value();
        }
        if (!storageChecked && startEpoch != null) {
            storageChecked = true;
            try {
                var saved = Storage.getValue(STORAGE_KEY);
                if (saved instanceof Dictionary) {
                    var restored = engine.restoreFromStorageDict(saved, startEpoch);
                    if (!restored) {
                        Storage.deleteValue(STORAGE_KEY);
                    }
                }
            } catch (e) {
            }
        }

        hrZoneRefreshTicks += 1;
        if (hrZoneRefreshTicks >= 5) {
            hrZoneRefreshTicks = 0;
            loadHrZones();
        }
        currentHr = info.currentHeartRate;

        var alerts = engine.computeTick(
            info.elapsedDistance,
            info.elapsedTime,
            info.timerTime,
            info.currentSpeed,
            info.timerState,
            startEpoch
        );
        if (alerts.size() > 0) {
            AlertManager.dispatchAlerts(alerts);
        }

        // Record custom .FIT fields only when timer is ON
        fitRecorder.record(
            engine.getCalculatedDistanceKm(),
            engine.getCurrentLapNumber(),
            engine.state,
            engine.getTotalTransSec(),
            engine.transCount,
            info.timerState
        );

        flushStorageIfNeeded();
    }

    public function onTimerLap() as Void {
        var alerts = engine.onTimerLap();
        if (alerts.size() > 0) {
            AlertManager.dispatchAlerts(alerts);
        }
        flushStorageIfNeeded();
    }

    public function onTimerReset() as Void {
        engine.onTimerReset();
        storageChecked = false;
        currentHr = null;
        flushStorageIfNeeded();
    }

    public function flushStorageIfNeeded() as Void {
        if (engine.storageShouldClear) {
            engine.storageShouldClear = false;
            engine.storageDirty = false;
            try {
                Storage.deleteValue(STORAGE_KEY);
            } catch (e) {
            }
            return;
        }
        if (engine.storageDirty) {
            engine.storageDirty = false;
            try {
                Storage.setValue(STORAGE_KEY, engine.toStorageDict());
            } catch (e) {
            }
        }
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }

        var lapText = engine.getCurrentLapNumber().toString();
        var desiredPillW = renderer.computePillWidthForText(dc, lapText);
        if (engine.geometryDirty ||
            renderer.needsRecompute(engine.config.lapsPerMicroCycle, engine.config.microCyclesPerMacro, desiredPillW)) {
            renderer.precomputeLayout(
                dc,
                dc.getWidth(),
                dc.getHeight(),
                engine.config.lapsPerMicroCycle,
                engine.config.microCyclesPerMacro,
                desiredPillW
            );
            engine.geometryDirty = false;
        }

        if (engine.isPreStart()) {
            renderer.drawPreStartScreen(dc, engine);
            return;
        }

        if (engine.isInTransition()) {
            renderer.drawTransitionOverlay(dc, engine);
            return;
        }

        renderer.drawMainDashboard(dc, engine, currentHr, getHrColor(currentHr));
    }
}
