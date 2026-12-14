import Toybox.Lang;
import Toybox.WatchUi;

//! The pages behind the glance: numbers, the summary, then the daily history.
class Pages extends WatchUi.ViewLoopFactory {

    function initialize() {
        ViewLoopFactory.initialize();
    }

    function getSize() as Number {
        return 3;
    }

    function getView(page as Number) as [ViewLoopFactory.Views] or [ViewLoopFactory.Views, ViewLoopFactory.Delegates] {
        // The docs call the delegate optional, but the app crashes on start without one.
        if (page == 2) {
            var history = new HistoryView();
            return [history, new HistoryDelegate(history)];
        }
        return [page == 0 ? new DetailView() : new SummaryView(), new WatchUi.BehaviorDelegate()];
    }
}
