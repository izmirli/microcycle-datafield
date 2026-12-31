import Toybox.Lang;
import Toybox.Math;

//! 12-sample 1 Hz rolling circular buffer for smoothed running pace.
class RollingPaceBuffer {
    public static const BUFFER_SIZE = 12;
    public static const MIN_SPEED_MPS = 0.5f;
    public static const MAX_PACE_SEC_PER_KM = 900.0f; // 15:00 /km

    private var samples as Array<Float>;
    private var head as Number;
    private var sampleCount as Number;
    private var sum as Float;

    public function initialize() {
        samples = new Array<Float>[BUFFER_SIZE];
        for (var i = 0; i < BUFFER_SIZE; i++) {
            samples[i] = 0.0f;
        }
        head = 0;
        sampleCount = 0;
        sum = 0.0f;
    }

    public function addSample(speedMps as Float?) as Void {
        if (speedMps == null) {
            return;
        }
        var v = (speedMps < 0.0f) ? 0.0f : speedMps;
        if (sampleCount == BUFFER_SIZE) {
            sum -= samples[head];
        } else {
            sampleCount += 1;
        }
        samples[head] = v;
        sum += v;
        head = (head + 1) % BUFFER_SIZE;
    }

    public function reset() as Void {
        for (var i = 0; i < BUFFER_SIZE; i++) {
            samples[i] = 0.0f;
        }
        head = 0;
        sampleCount = 0;
        sum = 0.0f;
    }

    public function getSampleCount() as Number {
        return sampleCount;
    }

    public function getAverageSpeedMps() as Float? {
        if (sampleCount == 0) {
            return null;
        }
        var avg = sum / sampleCount.toFloat();
        if (avg < 0.0f) {
            return 0.0f;
        }
        return avg;
    }

    //! Returns smoothed pace in sec/km, or null if standing still / invalid (>15:00/km).
    public function getSmoothedPaceSecPerKm() as Float? {
        var avg = getAverageSpeedMps();
        if (avg == null || avg < MIN_SPEED_MPS) {
            return null;
        }
        var paceSec = 1000.0f / avg;
        if (paceSec > MAX_PACE_SEC_PER_KM) {
            return null;
        }
        return paceSec;
    }

    public static function formatPace(paceSec as Float?) as String {
        if (paceSec == null) {
            return "--:--";
        }
        var totalSec = Math.round(paceSec).toNumber();
        if (totalSec <= 0 || totalSec > 900) {
            return "--:--";
        }
        var mins = totalSec / 60;
        var secs = totalSec % 60;
        return mins.toString() + ":" + secs.format("%02d");
    }
}
