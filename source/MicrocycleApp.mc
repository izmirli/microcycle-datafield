import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! Application entry point for the Microcycle Transition Connect IQ Data Field.
class MicrocycleApp extends Application.AppBase {
    private var engine as RaceStateEngine;
    private var view as MicrocycleView;

    public function initialize() {
        Application.AppBase.initialize();
        var cfg = Config.loadFromProperties();
        engine = new RaceStateEngine(cfg);
        view = new MicrocycleView(engine);
    }

    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        return [view];
    }

    public function getSettingsView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] or Null {
        return MicrocycleSettingsMenu.create(engine, view);
    }

    //! Hot-reload updated settings without resetting completedLaps or active state.
    public function onSettingsChanged() as Void {
        var newCfg = Config.loadFromProperties();
        engine.applySettings(newCfg);
        WatchUi.requestUpdate();
    }
}
