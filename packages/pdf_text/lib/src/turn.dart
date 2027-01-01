import 'dart:ffi';

@Native<Void Function()>(symbol: 'pdf_text_take_turn')
external void _take();

@Native<Void Function()>(symbol: 'pdf_text_end_turn')
external void _end();

bool _isMine = false;

/// Does [work] while no other isolate does any here. PDFium must only be used in this, also to start it,
/// because it crashes if two threads use it at once.
///
/// It waits without doing anything else, so the isolate that draws the screen shouldn't call it.
T inTurn<T>(T Function() work) {
  // One within another would wait for itself.
  if (_isMine) return work();
  _take();
  _isMine = true;
  try {
    final result = work();
    assert(result is! Future, 'It would go on after its turn.');
    return result;
  } finally {
    _isMine = false;
    _end();
  }
}
