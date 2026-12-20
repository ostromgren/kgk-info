# KGK Info

A Flutter Android app with a Karlstad GK home-screen widget. The widget shows
the published daily 18-hole and 9-hole course information, followed by today's
shop opening hours. It reads the club homepage and displays winter closure when
all course loops are marked closed.

Add the widget from Android's home-screen widget picker. It refreshes when added
and at approximately 06:00 and 10:00 local time. Android may defer inexact
alarms slightly to save battery.

## Development

```sh
flutter pub get
flutter test
flutter analyze
flutter build apk
```
