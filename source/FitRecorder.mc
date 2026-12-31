import Toybox.Activity;
import Toybox.FitContributor;
import Toybox.Lang;
import Toybox.WatchUi;

//! Manages the 3 custom record-level .FIT developer fields.
class FitRecorder {
    private var distField as FitContributor.Field?;
    private var lapField as FitContributor.Field?;
    private var stateField as FitContributor.Field?;

    public function initialize(dataField as WatchUi.DataField) {
        distField = null;
        lapField = null;
        stateField = null;

        try {
            distField = dataField.createField(
                "course_dist_km",
                0,
                FitContributor.DATA_TYPE_FLOAT,
                { :mesgType => FitContributor.MESG_TYPE_RECORD, :units => "km" }
            );
            lapField = dataField.createField(
                "course_lap",
                1,
                FitContributor.DATA_TYPE_UINT16,
                { :mesgType => FitContributor.MESG_TYPE_RECORD, :units => "lap" }
            );
            stateField = dataField.createField(
                "trans_state",
                2,
                FitContributor.DATA_TYPE_UINT8,
                { :mesgType => FitContributor.MESG_TYPE_RECORD, :units => "state" }
            );
        } catch (e) {
            distField = null;
            lapField = null;
            stateField = null;
        }
    }

    //! Writes developer fields ONLY when timerState == TIMER_STATE_ON.
    public function record(
        distKm as Float,
        currentLap as Number,
        transState as Number,
        timerState as Number?
    ) as Void {
        if (timerState != Activity.TIMER_STATE_ON) {
            return;
        }
        try {
            if (distField != null) {
                distField.setData(distKm);
            }
            if (lapField != null) {
                lapField.setData(currentLap);
            }
            if (stateField != null) {
                stateField.setData(transState);
            }
        } catch (e) {
        }
    }
}
