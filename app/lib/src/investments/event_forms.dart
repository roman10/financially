import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// What a person can say about an investment that no file tells of. Each is a link and the form
/// that it opens.
enum EventForm {
  split('Add a share split', 'How was {} split?'),
  move('Add a move to another account', 'How many of {} moved to another account?'),
  merger(
    'Add a merger',
    'What did {} become?',
    note: 'If a part of a share was paid out in money, add that as a sale afterwards.',
  ),
  spinOff(
    'Add a spin-off or rights',
    'What did {} give you?',
    note:
        'The company publishes which part of the cost goes to the new shares. It is 0 for rights that '
        'you got for nothing.',
  ),
  rightsUsed('Used to buy shares', 'What did you buy with {}?'),
  expired(
    'Worth nothing now',
    'How many of {} are gone?',
    note: 'What they cost counts as a loss.',
  );

  const EventForm(this.link, this._asks, {this.note});

  /// What opens it.
  final String link;
  final String _asks;
  final String? note;

  /// With the name of an investment.
  String asksAbout(InvestmentShown investment) => _asks.replaceFirst('{}', investment.name);

  /// Whether it makes sense for [investment]. [accounts] are all that can hold units.
  bool fits(InvestmentShown investment, List<HoldingAccount> accounts) => switch (this) {
    move =>
      investment.accounts.isNotEmpty &&
          accounts.any((one) => investment.accounts.any((other) => other != one)),
    rightsUsed || expired => investment.accounts.isNotEmpty,
    split || merger || spinOff => true,
  };

  /// What is asked, with what is there at first.
  List<(String label, String first)> fields(InvestmentShown investment, Day today) {
    final currency = investment.cost.currency;
    return switch (this) {
      split => [('New shares', ''), ('For every old', '1'), ('First day with new ones', '')],
      move => [('How many', ''), ('Day', today.full)],
      merger => [
        ('Code of the new one', ''),
        ('New shares', ''),
        ('For every old', '1'),
        ('First day with new ones', ''),
        ('Money that came too, in $currency', ''),
        ('Then one new share was worth', ''),
      ],
      spinOff => [
        ('Code of the new one', ''),
        ('New ones', ''),
        ('For every old', '1'),
        ('First day with new ones', ''),
        ('Part of the cost, in %', ''),
      ],
      rightsUsed => [
        ('How many you used', ''),
        ('Code of the shares', ''),
        ('How many shares came', ''),
        ('What you paid, in $currency', ''),
        ('Day', today.full),
      ],
      expired => [('How many', ''), ('Day', today.full)],
    };
  }

  /// The accounts to choose, each with whether it is one that has some of the investment, and
  /// whether it can stay open.
  List<({String label, String asks, bool isHolder, bool isOptional})> get choices => switch (this) {
    move => const [
      (label: 'From', asks: 'From which account?', isHolder: true, isOptional: false),
      (label: 'To', asks: 'To which account?', isHolder: false, isOptional: false),
    ],
    merger => const [
      (label: 'Money to', asks: 'Which account got the money?', isHolder: false, isOptional: true),
    ],
    rightsUsed => const [
      (label: 'In', asks: 'In which account?', isHolder: true, isOptional: false),
      (label: 'Paid from', asks: 'Which account paid?', isHolder: false, isOptional: false),
    ],
    expired => const [(label: 'In', asks: 'In which account?', isHolder: true, isOptional: false)],
    split || spinOff => const [],
  };

  /// What to save, from [fields] and [choices] as a person has filled them in.
  LedgerChange<Message> changeOf(
    InvestmentShown investment,
    List<String> texts,
    List<String?> accounts,
    Day today,
  ) {
    final InvestmentShown(:code, cost: Money(:currency)) = investment;
    return switch (this) {
      split => RecordSplit(code, units: texts[0], before: texts[1], day: texts[2], today: today),
      move => RecordMove(
        code,
        units: texts[0],
        day: texts[1],
        from: accounts[0]!,
        to: accounts[1]!,
        today: today,
      ),
      merger => RecordMerger(
        code,
        into: texts[0],
        units: texts[1],
        before: texts[2],
        day: texts[3],
        cash: texts[4],
        price: texts[5],
        currency: currency,
        to: accounts[0],
        today: today,
      ),
      spinOff => RecordSpinOff(
        code,
        into: texts[0],
        units: texts[1],
        before: texts[2],
        day: texts[3],
        percent: texts[4],
        today: today,
      ),
      rightsUsed => RecordRightsUsed(
        code,
        units: texts[0],
        into: texts[1],
        got: texts[2],
        paid: texts[3],
        day: texts[4],
        currency: currency,
        account: accounts[0]!,
        from: accounts[1]!,
        today: today,
      ),
      expired => RecordExpiry(
        code,
        units: texts[0],
        day: texts[1],
        account: accounts[0]!,
        today: today,
      ),
    };
  }
}

/// Asks what [form] needs to know about an investment, and saves it.
class EventPanel extends StatefulWidget {
  const EventPanel(
    this.form,
    this.investment, {
    required this.accounts,
    required this.today,
    required this.onDone,
    super.key,
  });
  final EventForm form;
  final InvestmentShown investment;

  /// Every account that can hold units or money.
  final List<HoldingAccount> accounts;
  final Day today;
  final VoidCallback onDone;

  @override
  State<EventPanel> createState() => _EventPanelState();
}

class _EventPanelState extends State<EventPanel> {
  late final _fields = [
    for (final (label, first) in widget.form.fields(widget.investment, widget.today))
      (label, TextEditingController(text: first)),
  ];
  late final _chosen = <String?>[
    for (final choice in widget.form.choices)
      choice.isHolder && widget.investment.accounts.length == 1
          ? widget.investment.accounts.single.account
          : null,
  ];
  final _focus = FocusNode();

  /// As many fit next to each other in the smallest window.
  static const _perRow = 3;

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    for (final (_, controller) in _fields) {
      controller.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  bool get _isChosen =>
      widget.form.choices.indexed.every((one) => one.$2.isOptional || _chosen[one.$1] != null);

  /// It stays open if something in it has to be put right.
  Future<void> _save() async {
    if (!_isChosen) return;
    final EventPanel(:form, :investment, :today, :onDone) = widget;
    final change = form.changeOf(
      investment,
      [for (final (_, controller) in _fields) controller.text],
      _chosen,
      today,
    );
    final said = await App.of(context).ledger.change(change);
    if (!mounted) return;
    said == null ? _focus.requestFocus() : onDone();
  }

  @override
  Widget build(BuildContext context) {
    final EventPanel(:form, :investment, :accounts, :onDone) = widget;
    return SmallForm(
      asks: form.asksAbout(investment),
      onDone: _isChosen ? () => unawaited(_save()) : null,
      onCancel: onDone,
      children: [
        for (var start = 0; start < _fields.length; start += _perRow)
          Row(
            spacing: 8,
            children: [
              for (final (i, (label, controller)) in _fields.indexed.skip(start).take(_perRow))
                Expanded(
                  child: Input(
                    label: label,
                    controller: controller,
                    focusNode: i == 0 ? _focus : null,
                    onSubmitted: (_) => unawaited(_save()),
                  ),
                ),
            ],
          ),
        if (form.choices.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, (:label, :asks, :isHolder, isOptional: _)) in form.choices.indexed)
                ChoiceMenu<String>(
                  label: label,
                  all: asks,
                  chosen: _chosen[i],
                  choices: [
                    for (final (:account, :name) in isHolder ? investment.accounts : accounts)
                      // Units can't move to where they are, but an account can pay for what it holds.
                      if (form != EventForm.move || account != _chosen[1 - i]) (account, name),
                  ],
                  onChosen: (account) => setState(() => _chosen[i] = account),
                ),
            ],
          ),
        if (form.note case final note?)
          Text(note, style: Type.small.copyWith(color: context.tones.ink2)),
      ],
    );
  }
}
