import 'dart:convert';
import 'dart:typed_data';

import '../xls/data.dart';

/// Reads XML from start to end, one tag or text at a time.
///
/// It knows only what Office files have. Anything else counts as damage, above all a DOCTYPE: with
/// one, a short file can name other files or grow without end.
class XmlReader {
  XmlReader(Uint8List bytes) : _text = _decoded(bytes);
  final String _text;
  int _at = 0;

  /// The tags that are open, without the prefix of their namespace. The last one is the innermost.
  final path = <String>[];

  /// After [next]: the name of the tag that starts or ends here, or null for text.
  String? name;

  /// Whether a tag starts here. If not, one ends, unless there is [text].
  bool isStart = false;
  String text = '';
  Map<String, String> _attributes = const {};

  /// Of an empty tag, whose end still has to be told.
  bool _endsHere = false, _hasRoot = false;

  static String _decoded(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw damaged;
    }
  }

  /// The value of [name], whatever the prefix of its namespace is.
  String? operator [](String name) => _attributes[name];

  /// Moves on to the next tag or text. False at the end.
  bool next() {
    text = '';
    if (_endsHere) {
      _endsHere = isStart = false;
      name = path.removeLast();
      return true;
    }
    while (_at < _text.length) {
      if (_text.codeUnitAt(_at) != 0x3c) {
        final end = _text.indexOf('<', _at);
        text = _plain(_text.substring(_at, end < 0 ? _text.length : end));
        _at = end < 0 ? _text.length : end;
        if (path.isEmpty) {
          if (text.trim().isNotEmpty) throw damaged;
          continue;
        }
        name = null;
        isStart = false;
        return true;
      }
      if (_skip('<?', '?>') || _skip('<!--', '-->')) continue;
      if (_text.startsWith('<![CDATA[', _at)) {
        final end = _text.indexOf(']]>', _at);
        if (end < 0 || path.isEmpty) throw damaged;
        text = _text.substring(_at + 9, end);
        _at = end + 3;
        name = null;
        isStart = false;
        return true;
      }
      _readTag();
      return true;
    }
    if (path.isNotEmpty || !_hasRoot) throw damaged;
    return false;
  }

  bool _skip(String start, String end) {
    if (!_text.startsWith(start, _at)) return false;
    final to = _text.indexOf(end, _at + start.length);
    if (to < 0) throw damaged;
    _at = to + end.length;
    return true;
  }

  static final _tag = RegExp(r'<(/?)(?:[\w.-]+:)?([\w.-]+)');
  static final _attribute = RegExp(
    r'''\s+((?:[\w.-]+:)?[\w.-]+)\s*=\s*(?:"([^"<]*)"|'([^'<]*)')''',
  );
  static final _tagEnd = RegExp(r'\s*(/?)>');

  void _readTag() {
    final tag = _tag.matchAsPrefix(_text, _at);
    if (tag == null) throw damaged;
    _at = tag.end;
    final attributes = <String, String>{};
    for (var a = _attribute.matchAsPrefix(_text, _at); a != null;) {
      final whole = a[1]!;
      if (!whole.startsWith('xmlns')) {
        attributes[whole.substring(whole.indexOf(':') + 1)] = _plain(a[2] ?? a[3]!);
      }
      _at = a.end;
      a = _attribute.matchAsPrefix(_text, _at);
    }
    final end = _tagEnd.matchAsPrefix(_text, _at);
    if (end == null) throw damaged;
    _at = end.end;
    name = tag[2];
    isStart = tag[1]!.isEmpty;
    if (isStart) {
      // No Office file goes this deep.
      if (path.length > 100 || path.isEmpty && _hasRoot) throw damaged;
      _hasRoot = true;
      path.add(name!);
      _attributes = attributes;
      _endsHere = end[1]!.isNotEmpty;
    } else {
      if (path.isEmpty || path.last != name || end[1]!.isNotEmpty) throw damaged;
      path.removeLast();
    }
  }

  static final _reference = RegExp('&(?:#([0-9]{1,7})|#x([0-9A-Fa-f]{1,6})|(\\w+))?;?');
  static const _named = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"};

  static String _plain(String text) => !text.contains('&')
      ? text
      : text.replaceAllMapped(_reference, (m) {
          final code = m[1] != null ? int.parse(m[1]!) : int.tryParse(m[2] ?? '', radix: 16);
          if (!m[0]!.endsWith(';') || code != null && code > 0x10ffff) throw damaged;
          return code != null ? String.fromCharCode(code) : _named[m[3]] ?? (throw damaged);
        });
}
