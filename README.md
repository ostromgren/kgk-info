# KGK Info

A Flutter Android app with a Karlstad GK home-screen widget. The widget shows
the published daily 18-hole and 9-hole course information, current and upcoming
four-hour temperature and weather-condition forecast intervals for the phone's location,
today's sunset there, and the shop's opening hours. It reads course and shop
information from the club homepage and displays winter closure when all course
loops are marked closed. The app also shows the daily forecast for the saved
phone location and Karlstad GK.

Add the widget from Android's home-screen widget picker. Weather refreshes about
hourly and when the phone moves about 1 km; Android may delay background location
updates to save battery. Course status and shop hours refresh at 07:00 and 09:00
local time. The widget displays the latest saved data from both sync schedules.

Weather forecasts and sunset times are provided by MET Norway's Locationforecast
and Sunrise APIs. Forecast temperatures are averaged from hourly samples in
fixed four-hour windows, including 22:00–02:00 and 02:00–06:00. The app and
widget show the current window and upcoming windows, so elapsed periods roll
off as the day advances. Enable location from the app to let the widget refresh its
selected phone location in the background. Without background access, the
widget continues using the last location saved while the app was open. If no
location has been saved yet, the golf and shop information still works, but
weather is unavailable. The app shows MET Norway's data license at the bottom.

## Development

```sh
flutter pub get
flutter test
flutter analyze
flutter build apk
```
