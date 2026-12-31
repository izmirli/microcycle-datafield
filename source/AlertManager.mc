import Toybox.Attention;
import Toybox.Lang;

//! Safe wrapper around Attention.vibrate() and Attention.playTone() for race cues.
module AlertManager {
    public function dispatchAlerts(alerts as Array<Number>) as Void {
        for (var i = 0; i < alerts.size(); i++) {
            dispatchOne(alerts[i]);
        }
    }

    public function dispatchOne(alertCode as Number) as Void {
        if (alertCode == RaceStateEngine.ALERT_PRE_TRANS ||
            alertCode == RaceStateEngine.ALERT_POST_LAP ||
            alertCode == RaceStateEngine.ALERT_WATCHDOG) {
            vibrate([
                new Attention.VibeProfile(100, 200),
                new Attention.VibeProfile(0, 150),
                new Attention.VibeProfile(100, 200)
            ]);
        } else if (alertCode == RaceStateEngine.ALERT_TRANS_START) {
            vibrate([
                new Attention.VibeProfile(100, 500)
            ]);
        } else if (alertCode == RaceStateEngine.ALERT_TRANS_END) {
            playTone(Attention.TONE_ALERT_HI);
            vibrate([
                new Attention.VibeProfile(100, 200),
                new Attention.VibeProfile(0, 150),
                new Attention.VibeProfile(100, 200),
                new Attention.VibeProfile(0, 150),
                new Attention.VibeProfile(100, 200)
            ]);
        } else if (alertCode == RaceStateEngine.ALERT_AUTOCORRECT) {
            vibrate([
                new Attention.VibeProfile(100, 300)
            ]);
        } else if (alertCode == RaceStateEngine.ALERT_TRANS_SKIPPED) {
            vibrate([
                new Attention.VibeProfile(100, 150)
            ]);
        }
    }

    function vibrate(pattern as Array<Attention.VibeProfile>) as Void {
        if (Attention has :vibrate) {
            try {
                Attention.vibrate(pattern);
            } catch (e) {
            }
        }
    }

    function playTone(tone as Attention.Tone) as Void {
        if (Attention has :playTone) {
            try {
                Attention.playTone(tone);
            } catch (e) {
            }
        }
    }
}
