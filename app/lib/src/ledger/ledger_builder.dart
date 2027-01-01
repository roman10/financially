import 'package:flutter/widgets.dart';
import 'package:views/views.dart';

import '../app.dart';
import '../parts/empty_state.dart';
import 'ledger_model.dart';

/// Shows what the ledger answers to [query], and again after each change.
///
/// When [query] becomes another one, it keeps showing the answer to the last one until the next is
/// there, so the answer itself has to say what it is about. While somebody types, it only asks for
/// the newest line, and not for each on the way there.
class LedgerBuilder<T> extends StatefulWidget {
  const LedgerBuilder({
    required this.query,
    required this.builder,
    this.waiting = const SizedBox.shrink(),
    this.of,
    super.key,
  });
  final LedgerQuery<T> query;
  final Widget Function(BuildContext context, T answer) builder;

  /// Before the first answer, which usually takes less than a frame or two.
  final Widget waiting;

  /// Another ledger than the one on screen. It needs another key then.
  final LedgerModel? of;

  @override
  State<LedgerBuilder<T>> createState() => _LedgerBuilderState<T>();
}

class _LedgerBuilderState<T> extends State<LedgerBuilder<T>> {
  /// The answer on screen, and the one that will take its place. Often the same.
  Answer<T>? _shown, _next;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_next == null) _askNext();
  }

  @override
  void didUpdateWidget(LedgerBuilder<T> old) {
    super.didUpdateWidget(old);
    if (_next!.isThere || !_next!.isAsking) _askNext();
  }

  void _askNext() {
    if (_next?.query == widget.query) return;
    final last = _next, next = (widget.of ?? App.of(context).ledger).answerTo(widget.query);
    _next = next;
    if (next.isThere) _show(next);
    // Before the last one goes, in case it is the same.
    next.addListener(_onAnswer);
    if (last != null && last != _shown) last.removeListener(_onAnswer);
  }

  void _show(Answer<T> answer) {
    final last = _shown;
    _shown = answer;
    if (last != null && last != answer) last.removeListener(_onAnswer);
  }

  void _onAnswer() => setState(() {
    final next = _next!;
    if (next.isAsking) return;
    _show(next);
    _askNext();
  });

  @override
  void dispose() {
    for (final answer in {?_shown, ?_next}) {
      answer.removeListener(_onAnswer);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_shown) {
    null => widget.waiting,
    Answer(trouble: final trouble?) => EmptyState(
      title: 'This can’t be shown',
      text: trouble.message,
    ),
    final shown => widget.builder(context, shown.value as T),
  };
}
