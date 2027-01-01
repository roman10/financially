import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../screen.dart';
import 'asked_all_view.dart';
import 'asked_for_view.dart';
import 'asked_which_view.dart';
import 'change_menu.dart';
import 'done_view.dart';
import 'matched_view.dart';
import 'review_flow.dart';
import 'review_list.dart';

/// The list and what is chosen in it, and all the keys.
class ReviewBody extends ReviewView {
  const ReviewBody(super.review, super.place, {super.key});

  @override
  State<ReviewBody> createState() => _ReviewBodyState();
}

class _ReviewBodyState extends ReviewFlow<ReviewBody> {
  /// It has the focus unless the person types or went on with Tab. The keys work with either.
  final _keys = FocusNode(debugLabel: 'Review'), _typing = FocusNode(debugLabel: 'Purpose');
  final _typed = TextEditingController();

  /// Which answer is chosen, if the person chose another than the proposed one.
  int? _option;

  @override
  void dispose() {
    _keys.dispose();
    _typing.dispose();
    _typed.dispose();
    super.dispose();
  }

  // ---- Moving

  @override
  void choose(Object? item) {
    _keys.requestFocus();
    super.choose(item);
  }

  @override
  void forgetOption() {
    super.forgetOption();
    _option = null;
    _typed.clear();
  }

  void _move(int by) {
    if (count == 0) return;
    final to = chosen == null ? (by > 0 ? 0 : count - 1) : (chosen! + by).clamp(0, count - 1);
    if (to != chosen) choose(at(to));
  }

  // ---- Answers

  /// What can be chosen for the question that is open, in groups with their names.
  List<PurposeGroup> _groupsFor(AskedFor asked) => switch (_typed.text.trim()) {
    '' => groupsFor(asked),
    final typed => [(null, matching(asked, typed))],
  };

  List<Purpose> _purposesFor(AskedFor asked) => [
    for (final (_, purposes) in _groupsFor(asked)) ...purposes,
  ];

  int? _optionFor(AskedFor asked, List<Purpose> purposes) {
    if (purposes.isEmpty) return null;
    if (_option case final option?) return min(option, purposes.length - 1);
    if (_typed.text.trim().isNotEmpty) return 0;
    final proposed = asked.proposal?.purpose;
    return proposed == null ? null : purposes.indexOf(proposed);
  }

  void _choosePurpose(int by) {
    final (int count, int? now, String Function(int) name) = switch (item) {
      final AskedFor asked => () {
        final purposes = _purposesFor(asked);
        return (purposes.length, _optionFor(asked, purposes), (int i) => purposes[i].name);
      }(),
      final AskedWhich asked => (
        asked.answers.length,
        _option ?? asked.nearest,
        (int i) => asked.answers[i],
      ),
      _ => (0, null, (_) => ''),
    };
    if (count == 0) return;
    final next = now == null ? (by > 0 ? 0 : count - 1) : (now + by).clamp(0, count - 1);
    setState(() => _option = next);
    say(name(next));
  }

  void _accept() {
    switch (item) {
      case final AskedAll asked:
        fileAll(asked);
      case final AskedFor asked:
        final purposes = _purposesFor(asked);
        if (_optionFor(asked, purposes) case final option?) file(asked, purposes[option]);
      case final AskedWhich asked:
        answerWhich(asked, _option ?? asked.nearest);
      case null when widget.review.next != null:
        goOn();
      default:
        break;
    }
  }

  void _separate(MatchedPair pair) {
    final other = pair.id == pair.first.entryId ? pair.other : pair.first;
    final i = chosen!;
    answers.give(pair.id, Separate(pair.id, other.entryId));
    choose(i < count ? at(i) : asked.firstOrNull);
  }

  // ---- Keys

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || ChangeMenu.hasFocus) return KeyEventResult.ignored;
    final key = event.logicalKey, isTyping = _typing.hasFocus;
    if (CommandKey.isAnotherPressed) return KeyEventResult.ignored;
    if (CommandKey.isPressed) {
      switch (key) {
        case LogicalKeyboardKey.arrowUp when count > 0:
          choose(at(0));
        case LogicalKeyboardKey.arrowDown when count > 0:
          choose(at(count - 1));
        case LogicalKeyboardKey.keyZ when !isTyping && answers.takeBack():
          break;
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    final isHere = _keys.hasPrimaryFocus, isNew = event is KeyDownEvent;
    // While an input method puts a word together, the keys are its own.
    if (isTyping && _typed.value.composing.isValid && !_typed.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final item = this.item;
    switch (key) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.arrowRight:
        _choosePurpose(1);
      case LogicalKeyboardKey.arrowLeft:
        _choosePurpose(-1);
      case LogicalKeyboardKey.pageDown || LogicalKeyboardKey.pageUp when scroll.hasClients:
        final ScrollPosition(:pixels, :viewportDimension, :maxScrollExtent) = scroll.position;
        final by = viewportDimension * (key == LogicalKeyboardKey.pageDown ? 0.9 : -0.9);
        scroll.jumpTo((pixels + by).clamp(0, maxScrollExtent));
      // Held down, it accepts only one.
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when isHere || isTyping:
        if (isNew) _accept();
      // Held down, it doesn't open the menu again that it just closed.
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when !isNew:
        break;
      case LogicalKeyboardKey.escape when isTyping || _typed.text.isNotEmpty:
        setState(forgetOption);
        _keys.requestFocus();
      case LogicalKeyboardKey.keyN when isHere && isNew && item is AskedWhich:
        answerWhich(item, item.candidates.length);
      case LogicalKeyboardKey.keyN when isHere && isNew && item is MatchedPair:
        _separate(item);
      default:
        final character = event.character;
        if (!isHere || item is! AskedFor || character == null || !_starts.hasMatch(character)) {
          return KeyEventResult.ignored;
        }
        // A field that gets the focus selects what is in it, and the next letter would replace this
        // one. So it gets the focus first.
        _typing.requestFocus();
        FocusManager.instance.applyFocusChangesIfNeeded();
        _typed.value = TextEditingValue(
          text: character,
          selection: TextSelection.collapsed(offset: character.length),
        );
        _onTyped(character);
    }
    return KeyEventResult.handled;
  }

  static final _starts = RegExp(r'^[\p{L}\p{Nd}]$', unicode: true);

  void _onTyped(String text) => setState(() => _option = null);

  @override
  Widget build(BuildContext context) {
    final Review(:month, :isEverywhere) = widget.review;
    if (month == null && !isEverywhere) {
      return const Focus(
        autofocus: true,
        child: EmptyState(
          title: 'Nothing left to review',
          text: 'What the app can’t tell by itself is asked here.',
        ),
      );
    }
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: month == null ? 'Questions of all months' : 'Questions of ${month.full}',
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 300,
              child: ReviewList(
                asked: asked,
                matched: matched,
                chosen: chosen,
                onChosen: (i) => choose(at(i)),
              ),
            ),
            const Rule.upright(),
            Expanded(
              child: switch (item) {
                null => _detail(null),
                final item => AmountsHere(
                  key: keyOf(item),
                  what: 'question',
                  builder: (_) => _detail(item),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _detail(Object? item) => switch (item) {
    final AskedAll asked => AskedAllView(
      asked,
      scroll: scroll,
      onAccepted: () => fileAll(asked),
      onIgnored: asked.by == null
          ? null
          : () => unawaited(App.of(context).ledger.change(IgnoreSuggestions([...asked.entryIds]))),
      onChanged: change,
      rowBuilder: (part, row) => ChangeMenu(
        part,
        groupsFor: (typed) => groupsToChange(part, typed),
        onChanged: (purpose) => change(part, purpose),
        onApart: () => askApart(part),
        builder: row,
      ),
    ),
    final AskedFor asked => AskedForView(
      asked,
      key: ValueKey(asked.id),
      scroll: scroll,
      groups: _groupsFor(asked),
      chosen: _optionFor(asked, _purposesFor(asked)),
      typed: _typed,
      typing: _typing,
      onTyped: _onTyped,
      onFiled: (purpose) => file(asked, purpose),
      onAccounts: withAccounts || _typed.text.trim().isNotEmpty
          ? null
          : () => setState(() => withAccounts = true),
      onOtherBank: withAccounts && _typed.text.trim().isEmpty ? _typing.requestFocus : null,
    ),
    final AskedWhich asked => AskedWhichView(
      asked,
      scroll: scroll,
      chosen: _option ?? asked.nearest,
      onAnswered: (option) => answerWhich(asked, option),
    ),
    final MatchedPair pair => MatchedView(pair, scroll: scroll, onSeparated: () => _separate(pair)),
    _ => DoneView(widget.review, matched: matched.length, onNext: goOn),
  };
}
