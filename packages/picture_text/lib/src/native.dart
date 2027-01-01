/// `src/picture_text.c`, and where the ONNX Runtime is.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

final class NativeReader extends Opaque {}

final class _OrtApiBase extends Opaque {}

@Native<Pointer<_OrtApiBase> Function()>(
  symbol: 'OrtGetApiBase',
  assetId: 'package:picture_text/onnxruntime',
)
external Pointer<_OrtApiBase> _runtime();

@Native<Pointer<NativeReader> Function(Pointer<_OrtApiBase>, Int)>(symbol: 'picture_text_open')
external Pointer<NativeReader> _open(Pointer<_OrtApiBase> base, int threads);

@Native<Void Function(Pointer<NativeReader>)>(symbol: 'picture_text_close')
external void closeReader(Pointer<NativeReader> reader);

@Native<Pointer<Utf8> Function(Pointer<NativeReader>)>(symbol: 'picture_text_letters')
external Pointer<Utf8> lettersOf(Pointer<NativeReader> reader);

@Native<Int Function(Pointer<NativeReader>, Pointer<Float>, Int, Int, Pointer<Float>)>(
  symbol: 'picture_text_find_lines',
)
external int findLines(
  Pointer<NativeReader> reader,
  Pointer<Float> pixels,
  int height,
  int width,
  Pointer<Float> likely,
);

@Native<
  Int Function(Pointer<NativeReader>, Pointer<Float>, Int, Int, Int, Pointer<Int32>, Pointer<Float>)
>(symbol: 'picture_text_read_line')
external int readLine(
  Pointer<NativeReader> reader,
  Pointer<Float> pixels,
  int height,
  int width,
  int most,
  Pointer<Int32> letters,
  Pointer<Float> likely,
);

/// Null where there is no runtime for this system, or where the system is too old for it.
Pointer<NativeReader>? openReader(int threads) {
  try {
    final reader = _open(_runtime(), threads);
    return reader == nullptr ? null : reader;
  } on ArgumentError {
    // Dart throws it if a library isn't there or can't be loaded.
    return null;
  }
}
