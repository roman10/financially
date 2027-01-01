import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

/// PDFium, ready for use, but only in an `inTurn`, as `withDocument` is.
///
/// The one that comes with pdfium_dart only finds the library from a folder of its own project. Dart
/// itself knows where it put the library, also for a program made with `dart build cli`. So this
/// asks where a function in it is, and opens that file.
final PDFium pdfium = _open()..FPDF_InitLibrary();

@Native<Void Function()>(symbol: 'FPDF_InitLibrary', assetId: 'package:pdfium_dart/libpdfium')
external void _initLibrary();

/// The same on an iPhone, where `hook/build.dart` brings the library and pdfium_dart brings none.
@Native<Void Function()>(symbol: 'FPDF_InitLibrary', assetId: 'package:pdf_text/libpdfium')
external void _initLibraryOnIPhone();

/// What `dladdr` says about an address. Only the first field is of use here.
final class _Where extends Struct {
  external Pointer<Utf8> file;
  external Pointer<Void> base;
  external Pointer<Utf8> symbol;
  external Pointer<Void> address;
}

@Native<Int Function(Pointer<Void>, Pointer<_Where>)>(symbol: 'dladdr')
external int _dladdr(Pointer<Void> address, Pointer<_Where> where);

PDFium _open() => using((arena) {
  final where = arena<_Where>();
  final inside = Platform.isIOS
      ? Native.addressOf<NativeFunction<Void Function()>>(_initLibraryOnIPhone)
      : Native.addressOf<NativeFunction<Void Function()>>(_initLibrary);
  if (_dladdr(inside.cast(), where) == 0) throw StateError('PDFium isn’t in any library.');
  return PDFium(DynamicLibrary.open(where.ref.file.toDartString()));
});
