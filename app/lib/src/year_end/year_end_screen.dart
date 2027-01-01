import 'package:material_ui/material_ui.dart';

import '../parts/steps.dart';
import '../reports/company_settings.dart';
import '../screen.dart';
import 'accountant_files.dart';

/// What a financial year of a business still needs, and the files about it for an accountant.
class YearEndScreen extends StatelessWidget {
  const YearEndScreen(this.place, {super.key});
  final YearEndPlace place;

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    return LedgerBuilder(
      query: YearEndQuery(year: place.year, today: today),
      waiting: const TopBar('Year end'),
      builder: (context, end) => Column(
        children: [
          TopBar(
            'Year end',
            beside: end == null
                ? null
                : SizedBox(
                    width: 130,
                    child: Steps(
                      of: 'year',
                      onEarlier: end.canGoEarlier
                          ? () => places.replace(YearEndPlace(year: end.year - 1))
                          : null,
                      onLater: end.canGoLater
                          ? () => places.replace(YearEndPlace(year: end.year + 1))
                          : null,
                      child: Text(
                        end.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Type.name,
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: end == null
                ? const EmptyState(
                    title: 'No year to finish yet',
                    text:
                        'Once a company has something in its ledger, this shows what a year needs.',
                  )
                : PageScroll(
                    key: const PageStorageKey('year-end'),
                    padding: const EdgeInsets.fromLTRB(28, 22, 28, 32),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 36,
                      children: [
                        Expanded(child: FocusTraversalGroup(child: _Year(end))),
                        SizedBox(
                          width: 288,
                          child: FocusTraversalGroup(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 26,
                              children: [
                                // Another year begins with what is usual.
                                AccountantFiles(end, key: ValueKey(end.year)),
                                const _NotInHere(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The answer, what the year came to, and what has to be right about it.
class _Year extends StatelessWidget {
  const _Year(this.end);
  final YearEnd end;

  @override
  Widget build(BuildContext context) {
    final app = App.of(context);
    final (:title, :text) = end.answer;
    final grey = TextStyle(color: context.tones.ink2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: type(20, weight: 640, spacing: -0.01, height: 1.25)),
        ),
        const SizedBox(height: 3),
        Text(text, style: grey),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: TextLink(
            'Change',
            said:
                '${end.days}, in ${end.currency}${end.isCurrencyChosen ? '' : ', the currency used most'}.',
            style: Type.small,
            label: '${end.days}, in ${end.currency}. Change the year end or the currency',
            onPressed: () => showCompanySettings(context, app),
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 34,
          runSpacing: 12,
          children: [
            for (final (:name, :amount, :note, :opens) in end.figures)
              _Figure(name, amount, note: note, opens: opens),
          ],
        ),
        const SizedBox(height: 22),
        for (final check in end.checks) ...[const Rule(), _Check(check)],
        const Rule(),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.name, this.amount, {required this.note, required this.opens});
  final String name, amount;
  final String? note;

  /// The report that has it. Null if none goes as far as the year does.
  final Place? opens;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: opens == null ? null : () => App.of(context).places.open(opens!),
    isLink: true,
    label: ['$name $amount', ?note].join('. '),
    radius: Sizes.rowRadius,
    builder: (context, state) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Text(name, style: Type.label.copyWith(color: context.tones.ink2)),
            if (state.isEnabled) PressSign.ofRow(context, state),
          ],
        ),
        Text(amount, style: type(18, weight: 620, height: 1.3)),
        if (note case final note?)
          Text(note, style: Type.small.copyWith(color: context.tones.ink2)),
      ],
    ),
  );
}

/// One thing that has to be right, with a tick or with what is in the way of it.
class _Check extends StatelessWidget {
  const _Check(this.check);
  final YearCheck check;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final YearCheck(:title, :issues, :done, :isDone) = check;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Semantics(
              label: isDone ? 'Done' : 'Not done',
              child: GlyphIcon(
                isDone ? Glyph.tick : Glyph.gap,
                stroke: 2,
                color: isDone ? tones.lead : tones.ink3,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(header: true, child: Text(title, style: Type.strong)),
                if (isDone) Text(done, style: TextStyle(color: tones.ink2)),
                for (final issue in issues) _Issue(issue),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Issue extends StatelessWidget {
  const _Issue(this.issue);
  final YearIssue issue;

  @override
  Widget build(BuildContext context) {
    final YearIssue(:title, :detail, :opens, :action) = issue;
    final tones = context.tones;
    return Pressable(
      onPressed: () => App.of(context).places.open(opens),
      label: '$title. $detail $action',
      isLink: true,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 1,
                children: [
                  Text(
                    title,
                    style: Type.name.copyWith(
                      decoration: state.isHovered ? TextDecoration.underline : null,
                    ),
                  ),
                  Text(detail, style: TextStyle(color: tones.ink2)),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text(action, style: Type.label.copyWith(color: tones.lead)),
                const PressSign(Glyph.forward),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What no bank file says, so that the person can tell the accountant.
class _NotInHere extends StatelessWidget {
  const _NotInHere();

  @override
  Widget build(BuildContext context) {
    final small = Type.small.copyWith(color: context.tones.ink2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 9,
      children: [
        Semantics(header: true, child: Text('Tell your accountant too', style: Type.heading)),
        Text('The banks’ files don’t say these, so nothing here counts them.', style: small),
        for (final (name, why) in notInBankFiles)
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Type.name),
                Text(why, style: small),
              ],
            ),
          ),
      ],
    );
  }
}
