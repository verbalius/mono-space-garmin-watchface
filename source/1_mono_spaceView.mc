import Toybox.Graphics;
import Toybox.Activity;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Weather;

class _1_mono_spaceView extends WatchUi.WatchFace {

    // Angular length of the Body Battery and Steps arcs, in degrees
    const ARC_LENGTH = 60;
    const ARC_WIDTH = 10;

    var _isSleeping as Boolean = false;
    var _timeLabel as Text or Null = null;
    var _secondsLabel as Text or Null = null;
    var _batteryLabel as Text or Null = null;
    var _dateLabel as Text or Null = null;
    var _heartRateLabel as Text or Null = null;
    var _weatherTempLabel as Text or Null = null;
    var _sunTimesLabel as Text or Null = null;
    var _sunSymbol as WatchUi.Bitmap or Null = null;
    var _lastHeartRate as Number or Null = null;
    var _lastHeartRateMoment as Time.Moment or Null = null;

    // Values refreshed at most once per minute (see refreshMinuteData)
    var _lastMinute as Number = -1;
    var _isGoldenIcon as Boolean = false;
    var _bodyBatterySweep as Number = 0;
    var _stepsSweep as Number = 0;

    // Sun times refreshed at most once per hour (see refreshSunTimes)
    var _sunHour as Number = -1;
    var _sunrise as Time.Moment or Null = null;
    var _sunset as Time.Moment or Null = null;
    var _tomorrowSunrise as Time.Moment or Null = null;

    function initialize() {
        WatchFace.initialize();
    }

    // Load your resources here
    function onLayout(dc as Dc) as Void {
        setLayout(Rez.Layouts.WatchFace(dc));

        _timeLabel = View.findDrawableById("TimeLabel") as Text;
        _secondsLabel = View.findDrawableById("SecondsLabel") as Text;
        _batteryLabel = View.findDrawableById("BatteryLabel") as Text;
        _dateLabel = View.findDrawableById("DateLabel") as Text;
        _heartRateLabel = View.findDrawableById("HeartRateLabel") as Text;
        _weatherTempLabel = View.findDrawableById("WeatherTempLabel") as Text;
        _sunTimesLabel = View.findDrawableById("SunTimesLabel") as Text;
        _sunSymbol = View.findDrawableById("SunSymbol") as WatchUi.Bitmap;
    }

    // Called when this View is brought to the foreground. Restore
    // the state of this View and prepare it to be shown. This includes
    // loading resources into memory.
    function onShow() as Void {
        _lastMinute = -1;
    }

    // Update the view. The system calls this every second in high power mode
    // and once a minute in low power mode, so no timer is needed.
    function onUpdate(dc as Dc) as Void {
        var clockTime = System.getClockTime();
        if (clockTime.min != _lastMinute) {
            _lastMinute = clockTime.min;
            refreshMinuteData(clockTime);
        }

        (_secondsLabel as Text).setText(_isSleeping ? "--" : clockTime.sec.format("%02d"));
        (_heartRateLabel as Text).setText(getHeartRateString());

        // Call the parent onUpdate function to redraw the layout
        View.onUpdate(dc);

        drawArcs(dc);
    }

    // Refresh everything that does not need to change every second
    function refreshMinuteData(clockTime as System.ClockTime) as Void {
        (_timeLabel as Text).setText(formatTime(clockTime.hour, clockTime.min, System.getDeviceSettings().is24Hour));
        (_dateLabel as Text).setText(getDate());

        var battery = getBattery();
        (_batteryLabel as Text).setText(battery.format("%d") + "%");
        (_batteryLabel as Text).setColor(getBatteryColorForLevel(battery));

        var conditions = getWeatherConditions();
        (_weatherTempLabel as Text).setText(getWeatherTemperatureString(conditions));

        refreshSunTimes(conditions, clockTime.hour);
        (_sunTimesLabel as Text).setText(getSunTimesString());

        // setBitmap loads the resource, so only call it when the icon changes
        var isGolden = isGoldenHour();
        if (isGolden != _isGoldenIcon) {
            _isGoldenIcon = isGolden;
            (_sunSymbol as WatchUi.Bitmap).setBitmap(isGolden ? Rez.Drawables.SunIconGolden : Rez.Drawables.SunIcon);
        }

        var activityInfo = Toybox.ActivityMonitor.getInfo();
        _bodyBatterySweep = getArcSweep(getBodyBattery(), 100);
        _stepsSweep = getArcSweep(activityInfo.steps, activityInfo.stepGoal);
    }

    function drawArcs(dc as Dc) as Void {
        var centerX = dc.getWidth() / 2;
        var centerY = dc.getHeight() / 2;
        var radius = centerY - ARC_WIDTH / 2;
        var bodyBatteryStart = 180 + ARC_LENGTH / 2;
        var stepsStart = -ARC_LENGTH / 2;

        dc.setPenWidth(ARC_WIDTH);

        dc.setColor(Graphics.COLOR_DK_BLUE, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(centerX, centerY, radius, Graphics.ARC_CLOCKWISE, bodyBatteryStart, bodyBatteryStart - ARC_LENGTH);

        // drawArc draws a full circle when start and end are equal, so skip empty arcs
        if (_bodyBatterySweep > 0) {
            dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(centerX, centerY, radius, Graphics.ARC_CLOCKWISE, bodyBatteryStart, bodyBatteryStart - _bodyBatterySweep);
        }

        dc.setColor(Graphics.COLOR_DK_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(centerX, centerY, radius, Graphics.ARC_COUNTER_CLOCKWISE, stepsStart, stepsStart + ARC_LENGTH);

        if (_stepsSweep > 0) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(centerX, centerY, radius, Graphics.ARC_COUNTER_CLOCKWISE, stepsStart, stepsStart + _stepsSweep);
        }
    }

    // Degrees of the arc to fill for value out of max, from 0 to ARC_LENGTH.
    // Any progress above zero fills at least one degree.
    function getArcSweep(value as Numeric or Null, max as Number or Null) as Number {
        if (value == null || max == null || value <= 0 || max <= 0) {
            return 0;
        }

        if (value >= max) {
            return ARC_LENGTH;
        }

        var sweep = (value.toFloat() * ARC_LENGTH / max).toNumber();
        return sweep < 1 ? 1 : sweep;
    }

    // The user has just looked at their watch: show fresh data straight away.
    function onExitSleep() as Void {
        _isSleeping = false;
        _lastMinute = -1;
    }

    // Prepare for once-per-minute updates. Redraw once so the seconds are
    // replaced by "--" instead of staying frozen on the screen.
    function onEnterSleep() as Void {
        _isSleeping = true;
        WatchUi.requestUpdate();
    }

    function getDate() as String {
        var now = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
        var weekday = now.day_of_week as String;
        if (weekday.length() > 3) {
            weekday = weekday.substring(0, 3) as String;
        }

        return Lang.format("$1$ $2$", [weekday, now.day]);
    }

    function getWeatherConditions() as Weather.CurrentConditions or Null {
        if (!(Toybox has :Weather) || !(Weather has :getCurrentConditions)) {
            return null;
        }

        return Weather.getCurrentConditions();
    }

    function getWeatherTemperatureString(conditions as Weather.CurrentConditions or Null) as String {
        if (conditions == null) {
            return "--";
        }

        var temperature = conditions.temperature;
        if (temperature == null) {
            return "--";
        }

        return formatTemperature(temperature, System.getDeviceSettings().temperatureUnits == System.UNIT_STATUTE);
    }

    // Weather temperatures are always in Celsius
    function formatTemperature(celsius as Numeric, useFahrenheit as Boolean) as String {
        if (useFahrenheit) {
            return Math.round(celsius * 9.0 / 5.0 + 32).format("%d") + "°F";
        }

        return celsius.format("%d") + "°C";
    }

    function getHeartRate() as Number or Null {
        var liveHeartRate = getLiveHeartRate();
        if (liveHeartRate != null) {
            _lastHeartRate = liveHeartRate;
            _lastHeartRateMoment = Time.now();
            return liveHeartRate;
        }

        var recentWindow = new Time.Duration(12);
        var heartrateIterator = Toybox.ActivityMonitor.getHeartRateHistory(recentWindow, true);
        var sample = heartrateIterator.next();

        while (sample != null) {
            var heartRate = sample.heartRate;
            if (isValidHeartRate(heartRate)) {
                if (isRecentHeartRateSample(sample, 8)) {
                    _lastHeartRate = heartRate;
                    _lastHeartRateMoment = Time.now();
                    return heartRate;
                }
            }

            sample = heartrateIterator.next();
        }

        if (_lastHeartRate != null && _lastHeartRateMoment != null) {
            var cacheAge = Time.now().subtract(_lastHeartRateMoment).value();
            if (cacheAge <= 12) {
                return _lastHeartRate;
            }
        }

        return null;
    }

    function getLiveHeartRate() as Number or Null {
        if (!(Toybox has :Activity) || !(Activity has :getActivityInfo)) {
            return null;
        }

        var activityInfo = Activity.getActivityInfo();
        if (activityInfo == null || !(activityInfo has :currentHeartRate)) {
            return null;
        }

        var heartRate = activityInfo.currentHeartRate;
        if (isValidHeartRate(heartRate)) {
            return heartRate;
        }

        return null;
    }

    function isValidHeartRate(heartRate as Number or Null) as Boolean {
        return heartRate != null && heartRate > 0 && heartRate != 255 &&
            (!(Toybox.ActivityMonitor has :INVALID_HR_SAMPLE) || heartRate != Toybox.ActivityMonitor.INVALID_HR_SAMPLE);
    }

    function isRecentHeartRateSample(sample as Toybox.ActivityMonitor.HeartRateSample or Null, maxAgeSeconds as Number) as Boolean {
        if (sample == null || sample.when == null) {
            return false;
        }

        var age = Time.now().subtract(sample.when).value();
        return age <= maxAgeSeconds;
    }

    function getHeartRateString() as String {
        var heartRate = getHeartRate();
        if (heartRate == null) {
            return "-";
        }
        return heartRate.format("%d");
    }

    function getBodyBattery() as Numeric or Null {
        if (!(Toybox has :SensorHistory) || !(Toybox.SensorHistory has :getBodyBatteryHistory)) {
            return null;
        }

        var iterator = Toybox.SensorHistory.getBodyBatteryHistory({
            :period => 1,
            :order => Toybox.SensorHistory.ORDER_NEWEST_FIRST
        });
        if (iterator == null) {
            return null;
        }

        var sample = iterator.next();
        return sample == null ? null : sample.data;
    }

    function getBattery() as Float {
        return Toybox.System.getSystemStats().battery;
    }

    function getBatteryColorForLevel(battery as Float) as Number {

        if (battery >= 80) {
            return Graphics.COLOR_GREEN;
        }

        if (battery >= 30) {
            return Graphics.COLOR_WHITE;
        }

        if (battery >= 15) {
            return Graphics.COLOR_YELLOW;
        }

        return Graphics.COLOR_RED;
    }

    // Recalculate sunrise and sunset when the hour changes, or keep retrying
    // every minute while no location is available.
    function refreshSunTimes(conditions as Weather.CurrentConditions or Null, hour as Number) as Void {
        if (hour == _sunHour) {
            return;
        }

        _sunHour = -1;
        _sunrise = null;
        _sunset = null;
        _tomorrowSunrise = null;

        if (conditions == null) {
            return;
        }

        if (!(Weather has :getSunrise) || !(Weather has :getSunset)) {
            return;
        }

        var location = conditions.observationLocationPosition;
        if (location == null) {
            return;
        }

        var now = Time.now();
        _sunrise = Weather.getSunrise(location, now);
        _sunset = Weather.getSunset(location, now);
        _tomorrowSunrise = Weather.getSunrise(location, now.add(new Time.Duration(Gregorian.SECONDS_PER_DAY)));
        _sunHour = hour;
    }

    // Time of the next sunrise or sunset
    function getSunTimesString() as String {
        var sunrise = _sunrise;
        var sunset = _sunset;
        if (sunrise == null || sunset == null) {
            return "--:--";
        }

        var nowMinutes = getMinutesSinceMidnight(Time.now());
        if (nowMinutes < getMinutesSinceMidnight(sunrise)) {
            return formatMomentToTime(sunrise);
        }

        if (nowMinutes < getMinutesSinceMidnight(sunset)) {
            return formatMomentToTime(sunset);
        }

        var tomorrowSunrise = _tomorrowSunrise;
        return tomorrowSunrise == null ? "--:--" : formatMomentToTime(tomorrowSunrise);
    }

    function formatMomentToTime(moment as Time.Moment) as String {
        var timeInfo = Gregorian.info(moment, Time.FORMAT_MEDIUM);
        return formatTime(timeInfo.hour, timeInfo.min, System.getDeviceSettings().is24Hour);
    }

    function formatTime(hour as Number, minute as Number, is24Hour as Boolean) as String {
        if (!is24Hour) {
            hour = hour % 12;
            if (hour == 0) {
                hour = 12;
            }
        }

        return Lang.format("$1$:$2$", [hour, minute.format("%02d")]);
    }

    function getMinutesSinceMidnight(moment as Time.Moment) as Number {
        var timeInfo = Gregorian.info(moment, Time.FORMAT_MEDIUM);
        return timeInfo.hour * 60 + timeInfo.min;
    }

    // True within an hour after sunrise or an hour before sunset
    function isGoldenHour() as Boolean {
        var sunrise = _sunrise;
        var sunset = _sunset;
        if (sunrise == null || sunset == null) {
            return false;
        }

        var nowMinutes = getMinutesSinceMidnight(Time.now());
        var sunriseMinutes = getMinutesSinceMidnight(sunrise);
        var sunsetMinutes = getMinutesSinceMidnight(sunset);
        var goldenWindow = 60;

        return (nowMinutes >= sunriseMinutes && nowMinutes <= sunriseMinutes + goldenWindow) ||
            (nowMinutes >= sunsetMinutes - goldenWindow && nowMinutes <= sunsetMinutes);
    }

}
