import 'package:views/views.dart';

/// Such as “today at 14:05” or “15 Dec at 9:00”.
String whenInWords(DateTime at, Day today) {
  final day = Day(at.year, at.month, at.day);
  final time = '${at.hour}:${'${at.minute}'.padLeft(2, '0')}';
  return '${day == today ? 'today' : day.near(today)} at $time';
}

/// Such as “Claude Desktop filed Kopi Corner under Eating out”, for what [change] says begins with a verb.
String byAgentInWords(ByAgent change) {
  final (:agent, :what, batchId: _) = change;
  return what.isEmpty
      ? '$agent made a change'
      : '$agent ${what[0].toLowerCase()}${what.substring(1)}';
}
