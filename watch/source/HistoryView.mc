import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! Third page: percent of the weekly limit used per day, this week against
//! last week. From the relay's "days" series, newest last, whose last entry is
//! the day of "ts". On colour screens it follows the native weekly charts:
//! icon, unit, one big number (this week's daily average, or the tapped day).
class HistoryView extends WatchUi.View {

    // Positions in percent of the screen.
    (:color) private const MARGIN = 15;
    (:color) private const ICON_Y = 7;
    (:color) private const UNIT_Y = 19;
    (:color) private const NUMBER_Y = 29;
    (:color) private const CHART_TOP = 41;
    (:color) private const CHART_BOTTOM = 78;
    (:color) private const LETTERS_Y = 84;
    // Width of the y-axis labels right of the chart.
    (:color) private const AXIS = 10;
    (:amoled) private const LAST_COLOR = 0x707070;
    (:amoled) private const GRID_COLOR = 0x303030;
    (:mip) private const LAST_COLOR = Graphics.COLOR_LT_GRAY;
    (:mip) private const GRID_COLOR = Graphics.COLOR_DK_GRAY;

    // The subscreen takes the top right: the title sits left of it, this
    // week's total inside it, last week's below the title.
    (:mono) private const MARGIN = 8;
    (:mono) private const TITLE_X = 32;
    (:mono) private const TITLE_Y = 17;
    (:mono) private const NUMBER_Y = 32;
    (:mono) private const CHART_TOP = 44;
    (:mono) private const CHART_BOTTOM = 74;
    (:mono) private const LETTERS_Y = 80;
    (:mono) private const AXIS = 0;

    private const LETTERS = "SMTWTFS";

    private var _days as Array = [];
    // Days between the last entry and today.
    private var _lastAgo as Number = 0;
    // Position of today in the week, 0 = its first day.
    private var _pos as Number = 0;
    // Tapped day of the week, or -1 for none.
    private var _sel as Number = -1;
    // Where the chart's day columns are, for taps.
    private var _x as Number = 0;
    private var _slot as Number = 0;
    private var _top as Number = 0;
    private var _bottom as Number = 0;

    function initialize() {
        View.initialize();
    }

    function onHide() as Void {
        _sel = -1;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        drawTop(dc);

        var s = Usage.snap();
        var days = s != null ? s["days"] : null;
        var ts = s != null ? s["ts"] : null;
        _slot = 0;
        if (!(days instanceof Array) || !(ts instanceof Number)) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, h / 2, Graphics.FONT_TINY,
                Usage.isConfigured() ? "Waiting for data" : "Set up in Connect", center);
            return;
        }
        _days = days;
        var today = Time.today().value();
        var t = Gregorian.info(new Time.Moment(ts), Time.FORMAT_SHORT);
        _lastAgo = (today - (ts - t.hour * 3600 - t.min * 60 - t.sec) + 43200) / 86400;

        var now = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var first = System.getDeviceSettings().firstDayOfWeek as Number;
        var pos = ((now.day_of_week as Number) - first + 7) % 7;
        _pos = pos;

        var x = w * MARGIN / 100;
        var cw = w * (100 - 2 * MARGIN) / 100;

        drawNumber(dc, x, h * NUMBER_Y / 100);

        // Scale to the busiest day, but never below an even share of the
        // week (100 / 7), which the dotted line marks. Then round up to a
        // whole number of grid steps, at most three.
        var max = 15;
        for (var ago = 0; ago < pos + 8; ago++) {
            var v = value(ago);
            if (v != null && v > max) {
                max = v;
            }
        }
        var step = 5;
        var steps = [10, 20, 25, 50, 100];
        for (var i = 0; i < steps.size() && (max + step - 1) / step > 3; i++) {
            step = steps[i];
        }
        var scale = (max + step - 1) / step * step;

        var top = h * CHART_TOP / 100;
        var ch = h * CHART_BOTTOM / 100 - top;
        cw = cw * (100 - AXIS) / 100;
        drawGrid(dc, x, top, cw, ch, scale, step);
        var slot = cw / 7;
        var bw = slot * 3 / 10;
        for (var k = 0; k < 7; k++) {
            var cx = x + slot * k + slot / 2;
            drawLastBar(dc, cx - bw - 1, top + ch, bw, barHeight(value(pos - k + 7), ch, scale));
            if (k <= pos) {
                drawThisBar(dc, cx + 1, top + ch, bw, barHeight(value(pos - k), ch, scale));
            }
            var d = (first - 1 + k) % 7;
            dc.setColor(k == (_sel >= 0 ? _sel : pos) ? Graphics.COLOR_WHITE : Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * LETTERS_Y / 100, Graphics.FONT_XTINY, LETTERS.substring(d, d + 1), center);
        }
        var py = top + ch - ch * 100 / 7 / scale;
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        for (var px = x; px < x + cw; px += 4) {
            dc.drawPoint(px, py);
        }

        _x = x;
        _slot = slot;
        _top = top;
        _bottom = h * (2 * LETTERS_Y - CHART_BOTTOM) / 100;
    }

    //! A tap on a day's column shows that day; on the same day again, or
    //! anywhere else, the average comes back.
    function tap(tx as Number, ty as Number) as Boolean {
        var k = -1;
        if (_slot > 0 && tx >= _x && tx < _x + 7 * _slot && ty >= _top && ty <= _bottom) {
            k = (tx - _x) / _slot;
        }
        if (k < 0 && _sel < 0) {
            return false;
        }
        _sel = k == _sel ? -1 : k;
        WatchUi.requestUpdate();
        return true;
    }

    //! This week's average per day so far, or null without data.
    private function average() as Number or Null {
        var total = 0;
        var n = 0;
        for (var ago = 0; ago <= _pos; ago++) {
            var v = value(ago);
            if (v != null) {
                total += v;
                n++;
            }
        }
        return n > 0 ? (total + n / 2) / n : null;
    }

    (:color)
    private function drawTop(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var icon = WatchUi.loadResource(Rez.Drawables.HistoryIcon) as Graphics.BitmapReference;
        dc.drawBitmap((w - icon.getWidth()) / 2, h * ICON_Y / 100 - icon.getHeight() / 2, icon);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * UNIT_Y / 100, Graphics.FONT_TINY, "Token usage",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    (:mono)
    private function drawTop(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() * TITLE_X / 100, dc.getHeight() * TITLE_Y / 100, Graphics.FONT_XTINY, "This week",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! One big number, centred: the average with "avg." on its baseline, or
    //! the tapped day's value on its own. A day this week has not reached
    //! shows last week's.
    (:color)
    private function drawNumber(dc as Graphics.Dc, x as Number, y as Number) as Void {
        var big = pct(average());
        var small = "avg.";
        if (_sel >= 0) {
            big = pct(value(_sel <= _pos ? _pos - _sel : _pos - _sel + 7));
            small = "";
        }
        var nf = Graphics.FONT_NUMBER_MILD;
        var sf = Graphics.FONT_TINY;
        var nw = dc.getTextWidthInPixels(big, nf);
        var gap = small.length() > 0 ? dc.getWidth() / 60 : 0;
        var left = (dc.getWidth() - nw - gap - dc.getTextWidthInPixels(small, sf)) / 2;
        var baseline = y + Graphics.getFontAscent(nf) / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(left, baseline - Graphics.getFontAscent(nf), nf, big, Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(left + nw + gap, baseline - Graphics.getFontAscent(sf), sf, small, Graphics.TEXT_JUSTIFY_LEFT);
    }

    //! This week's total goes in the subscreen, under the "This week" title;
    //! last week's on one line left of it. No touch screen, so no tapping.
    (:mono)
    private function drawNumber(dc as Graphics.Dc, x as Number, y as Number) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var sub = WatchUi.getSubscreen();
        if (sub != null) {
            dc.drawText((sub.x as Number) + sub.width / 2, (sub.y as Number) + sub.height / 2, Graphics.FONT_LARGE,
                pct(sum(0, _pos + 1, false)), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        dc.drawText(x, y, Graphics.FONT_TINY, "Last wk " + pct(sum(_pos + 1, _pos + 8, true)),
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! Usage that many days before today, or null if the series has no entry.
    private function value(ago as Number) as Number or Null {
        var i = _days.size() - 1 - (ago - _lastAgo);
        if (ago < _lastAgo || i < 0) {
            return null;
        }
        var v = _days[i];
        return v instanceof Number ? v : null;
    }

    //! Sum over days [from, to) before today. A past period with a gap is
    //! unknown (null); the current one counts what there is so far, if any.
    private function sum(from as Number, to as Number, whole as Boolean) as Number or Null {
        var total = 0;
        var known = false;
        for (var ago = from; ago < to; ago++) {
            var v = value(ago);
            if (v != null) {
                total += v;
                known = true;
            } else if (whole) {
                return null;
            }
        }
        return known ? total : null;
    }

    private function pct(v as Number or Null) as String {
        return v != null ? v + "%" : "--";
    }

    private function barHeight(v as Number or Null, ch as Number, scale as Number) as Number {
        if (v == null || v <= 0) {
            return 0;
        }
        var bh = v * ch / scale;
        return bh < 2 ? 2 : bh;
    }

    //! Horizontal gridlines with their values on the right, like native charts.
    (:color)
    private function drawGrid(dc as Graphics.Dc, x as Number, top as Number, cw as Number, ch as Number,
                              scale as Number, step as Number) as Void {
        for (var v = 0; v <= scale; v += step) {
            var y = top + ch - ch * v / scale;
            dc.setColor(GRID_COLOR, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, y, cw, 1);
            if (v > 0) {
                dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
                dc.drawText(x + cw + 4, y, Graphics.FONT_XTINY, v == scale ? v + "%" : v.toString(),
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            }
        }
    }

    (:mono)
    private function drawGrid(dc as Graphics.Dc, x as Number, top as Number, cw as Number, ch as Number,
                              scale as Number, step as Number) as Void {
    }

    (:color)
    private function drawLastBar(dc as Graphics.Dc, x as Number, bottom as Number, bw as Number, bh as Number) as Void {
        drawBar(dc, x, bottom, bw, bh, LAST_COLOR);
    }

    (:color)
    private function drawThisBar(dc as Graphics.Dc, x as Number, bottom as Number, bw as Number, bh as Number) as Void {
        drawBar(dc, x, bottom, bw, bh, Usage.ORANGE);
    }

    //! Rounded top, full colour there, darkening toward the baseline in bands
    //! like native chart bars. One flat band on 64-colour screens.
    (:color)
    private function drawBar(dc as Graphics.Dc, x as Number, bottom as Number, bw as Number, bh as Number, base as Number) as Void {
        if (bh <= 0) {
            return;
        }
        var top = bottom - bh;
        var r = bw / 2 < bh ? bw / 2 : bh;
        dc.setColor(base, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, top, bw, bh, r);
        dc.fillRectangle(x, top + r, bw, bh - r);
        var steps = Usage.GRADIENT_STEPS;
        for (var i = 1; i < steps; i++) {
            var t = 100 - i * 55 / steps;
            var c = ((((base >> 16) & 0xFF) * t / 100) << 16) | ((((base >> 8) & 0xFF) * t / 100) << 8) | ((base & 0xFF) * t / 100);
            var y0 = top + bh * i / steps;
            dc.setColor(c, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, y0, bw, top + bh * (i + 1) / steps - y0);
        }
    }

    //! 1-bit: last week as an outline, this week solid.
    (:mono)
    private function drawLastBar(dc as Graphics.Dc, x as Number, bottom as Number, bw as Number, bh as Number) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        if (bh > 0) {
            dc.drawRectangle(x, bottom - bh, bw, bh);
        }
    }

    (:mono)
    private function drawThisBar(dc as Graphics.Dc, x as Number, bottom as Number, bw as Number, bh as Number) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, bottom - bh, bw, bh);
    }
}

//! Passes taps on to the history page.
class HistoryDelegate extends WatchUi.BehaviorDelegate {

    private var _view as HistoryView;

    function initialize(view as HistoryView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onTap(evt as WatchUi.ClickEvent) as Boolean {
        var c = evt.getCoordinates();
        return _view.tap(c[0], c[1]);
    }
}
