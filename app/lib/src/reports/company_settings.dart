import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ledger/ledger_switcher.dart';
import '../parts/sheet.dart';
import '../phone/phone_sheet.dart';
import '../screen.dart';

/// Lets the person choose the reporting currency and the financial year of a business. Nothing happens
/// for another ledger, or for an empty one.
Future<void> showCompanySettings(BuildContext context, App app) async {
  final CompanySettings? settings;
  try {
    settings = await app.ledger.ask(const CompanySettingsQuery());
  } on LedgerTrouble catch (trouble) {
    return app.toasts.trouble(trouble);
  }
  if (settings == null || !context.mounted) return;
  Widget form(BuildContext _) => _CompanyForm(app, settings!);
  if (isPhone(context)) return showPhoneSheet<void>(context, form);
  final sheet = showSheet<void>(Navigator.of(context), form);
  await switch (app.switcher) {
    final LedgerSwitcher switcher => switcher.whileSheet(sheet),
    null => sheet,
  };
}

class _CompanyForm extends StatefulWidget {
  const _CompanyForm(this.app, this.settings);
  final App app;
  final CompanySettings settings;

  @override
  State<_CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends State<_CompanyForm> {
  late String? _currency = widget.settings.currency;
  late FinancialYear _year = widget.settings.year;

  void _save() {
    final _CompanyForm(:app, :settings) = widget;
    Navigator.of(context).pop();
    if (_currency == settings.currency && _year == settings.year) return;
    // The message and its Undo are in the window.
    unawaited(
      app.ledger.change(
        SaveCompanySettings(currency: _currency, yearEnd: _year.end, today: app.today),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fields = [
      _field(
        'Reporting currency',
        'Totals and reports are in it. Each account keeps its own.',
        ChoiceMenu<String>(
          label: 'Reporting currency',
          all: 'The most used, ${widget.settings.usual}',
          chosen: _currency,
          choices: [for (final code in widget.settings.currencies) (code, code)],
          onChosen: (currency) => setState(() => _currency = currency),
        ),
      ),
      const SizedBox(height: 18),
      _field(
        'Financial year ends in',
        _year == FinancialYear.calendar
            ? '“Year” in Reports is January to December.'
            : '“Year” in Reports is ${_said(_year.months(2030).first)} to ${_year.endName}, called '
                  'FY and the year that it ends in.',
        ChoiceMenu<int>(
          label: 'Financial year ends in',
          all: FinancialYear.calendar.endName,
          chosen: _year == FinancialYear.calendar ? null : _year.end,
          choices: [for (var month = 1; month < 12; month++) (month, FinancialYear(month).endName)],
          onChosen: (month) => setState(() => _year = FinancialYear(month ?? 12)),
        ),
      ),
    ];
    const title = 'Company settings';
    if (!isPhone(context)) {
      return Sheet(
        title: title,
        actions: [
          const CancelButton(),
          Button('Save', onPressed: _save),
        ],
        children: fields,
      );
    }
    return SheetList(
      title: title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...fields,
              const SizedBox(height: 22),
              Button('Save', onPressed: _save),
            ],
          ),
        ),
      ],
    );
  }

  static String _said(Month month) => month.name;

  Widget _field(String name, String about, Widget choice) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      ExcludeSemantics(child: Text(name, style: Type.label)),
      choice,
      Text(about, style: Type.small.copyWith(color: context.tones.ink2)),
    ],
  );
}
