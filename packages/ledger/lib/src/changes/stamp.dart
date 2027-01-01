// A stamp is a hybrid logical clock written as text: 15 digits of milliseconds, 6 digits that
// count up within a millisecond, and the device. The numbers have a fixed width and devices are
// plain ASCII, so stamps sort the same way in Dart, in SQLite and on every device.

/// The end of the year 9999.
const _lastTime = 253402300799999;
const _lastCount = 999999;

final _stamp = RegExp(r'^(\d{15})-\d{6}-(.+)$');
final _device = RegExp(r'^[ -~]{1,64}$');

bool isDevice(String text) => _device.hasMatch(text);

bool isStampOf(String device, String text) {
  final match = _stamp.firstMatch(text);
  return match != null && match[2] == device && int.parse(match[1]!) <= _lastTime;
}

/// The milliseconds in a stamp.
int timeOf(String stamp) => int.parse(stamp.substring(0, 15));

/// A stamp later than [latest], whatever the clock reading [now] says.
String nextStamp(String device, {required String? latest, required int now}) {
  var time = now.clamp(0, _lastTime);
  var count = 0;
  if (latest != null) {
    final seen = timeOf(latest);
    if (seen >= time) {
      time = seen;
      count = int.parse(latest.substring(16, 22)) + 1;
    }
  }
  if (count > _lastCount) {
    time++;
    count = 0;
  }
  if (time > _lastTime) {
    throw StateError('Nothing can be saved because a device clock was set to the year 9999.');
  }
  return '${'$time'.padLeft(15, '0')}-${'$count'.padLeft(6, '0')}-$device';
}
