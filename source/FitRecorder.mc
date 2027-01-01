import Toybox.Activity;
import Toybox.FitContributor;
import Toybox.Lang;
import Toybox.WatchUi;

//! Manages the 3 record-level and 2 session-level custom .FIT developer fields.
class FitRecorder {
    private var distField as FitContributor.Field?;
    private var lapField as FitContributor.Field?;
    private var stateField as FitContributor.Field?;
    private var totalTransSecField as FitContributor.Field?;
    private var transCountField as FitContributor.Field?;

    public function initialize(dataField as WatchUi.DataField) {
        distField = null;
        lapField = null;
        stateField = null;
        totalTransSecField = null;
        transCountField = null;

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
            totalTransSecField = dataField.createField(
                "total_trans_sec",
                3,
                FitContributor.DATA_TYPE_UINT32,
                { :mesgType => FitContributor.MESG_TYPE_SESSION, :units => "s" }
            );
            transCountField = dataField.createField(
                "trans_count",
                4,
                FitContributor.DATA_TYPE_UINT16,
                { :mesgType => FitContributor.MESG_TYPE_SESSION, :units => "cnt" }
            );
        } catch (e) {
            distField = null;
            lapField = null;
            stateField = null;
            totalTransSecField = null;
            transCountField = null;
        }
    }

    //! Writes developer fields ONLY when timerState == TIMER_STATE_ON.
    public function record(
        distKm as Float,
        currentLap as Number,
        transState as Number,
        totalTransSec as Number,
        transCount as Number,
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
            if (totalTransSecField != null) {
                totalTransSecField.setData(totalTransSec);
            }
            if (transCountField != null) {
                transCountField.setData(transCount);
            }
        } catch (e) {
        }
    }
}
