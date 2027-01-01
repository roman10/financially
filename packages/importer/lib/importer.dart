/// Reads bank files into statements.
library;

export 'src/built_in.g.dart' show builtInReading;
export 'src/changed_layout.dart' show ChangedLayout, changedLayout;
export 'src/facts.dart' show Fact, FactDay, patternForLine;
export 'src/fingerprint.dart';
export 'src/format.dart' show Format;
export 'src/formats.dart';
export 'src/found.dart';
export 'src/labels.dart';
export 'src/look.dart';
export 'src/packed.dart';
export 'src/read.dart' show onlyToKnow, readStatement;
export 'src/recognise.dart' show NotRecognised;
export 'src/rows.dart' show Row;
export 'src/scramble.dart' show scrambled;
export 'src/shared_format.dart';
export 'src/unknown_file.dart' show bankFor, bankNamedIn, isLikeCard, isLikeTrades;
