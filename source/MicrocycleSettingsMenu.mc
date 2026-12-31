import Toybox.Lang;
import Toybox.WatchUi;

//! On-device Menu2 delegate for mid-activity manual correction (+1 Lap, -1 Lap, Cancel Transition).
class MicrocycleSettingsMenuDelegate extends WatchUi.Menu2InputDelegate {
    public static const ITEM_ADD_LAP = :add_lap;
    public static const ITEM_SUB_LAP = :sub_lap;
    public static const ITEM_CANCEL_TRANS = :cancel_trans;

    private var engine as RaceStateEngine;
    private var view as MicrocycleView;

    public function initialize(sharedEngine as RaceStateEngine, sharedView as MicrocycleView) {
        WatchUi.Menu2InputDelegate.initialize();
        engine = sharedEngine;
        view = sharedView;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == ITEM_ADD_LAP) {
            var alerts = engine.manualAddLap();
            if (alerts.size() > 0) {
                AlertManager.dispatchAlerts(alerts);
            }
        } else if (id == ITEM_SUB_LAP) {
            engine.manualSubtractLap();
        } else if (id == ITEM_CANCEL_TRANS) {
            engine.manualCancelTransition();
        }
        view.flushStorageIfNeeded();
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
    }

    public function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
    }
}

//! Factory for the on-device settings Menu2.
module MicrocycleSettingsMenu {
    public function create(engine as RaceStateEngine, view as MicrocycleView) as [WatchUi.Views, WatchUi.InputDelegates] {
        var menu = new WatchUi.Menu2({ :title => WatchUi.loadResource(Rez.Strings.MenuTitle) as String });
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuAddLap) as String,
            "Lap " + engine.getCurrentLapNumber().toString(),
            MicrocycleSettingsMenuDelegate.ITEM_ADD_LAP,
            null
        ));
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuSubLap) as String,
            "Lap " + engine.getCurrentLapNumber().toString(),
            MicrocycleSettingsMenuDelegate.ITEM_SUB_LAP,
            null
        ));
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuCancelTrans) as String,
            null,
            MicrocycleSettingsMenuDelegate.ITEM_CANCEL_TRANS,
            null
        ));
        return [menu, new MicrocycleSettingsMenuDelegate(engine, view)];
    }
}
