import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../shell/open_link.dart';
import '../shell/window.dart';
import 'take_files.dart';

/// Files that somebody gave the app and that aren't in the ledger, by bank, with what to do about each.
class NotInList extends StatelessWidget {
  const NotInList(this.waiting, {required this.onAdd, super.key});
  final List<NotIn> waiting;

  /// Asks for other files.
  final VoidCallback onAdd;

  /// The rest of the names is only counted.
  static const _mostNames = 3;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [for (final of in waiting) _group(context, of)],
  );

  Widget _group(BuildContext context, NotIn of) {
    final tones = context.tones, app = App.of(context);
    final from = of.bank == null ? '' : ' from ${of.bank}', instead = of.instead;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(of.title, style: Type.name),
                Text(
                  listedUpTo(_mostNames, of.names),
                  style: Type.small.copyWith(color: tones.ink3),
                ),
                const SizedBox(height: 3),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Text(
                    of.how(canLabelHere: !isPhone(context)),
                    style: TextStyle(color: tones.ink2),
                  ),
                ),
              ],
            ),
          ),
          if (instead != null)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: _Steps(instead)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (instead != null)
                Button(
                  'Open ${instead.bank}',
                  says: 'Open ${instead.bank} in your browser',
                  onPressed: () => unawaited(openLink(instead.link, app.toasts)),
                ),
              if (of.canAdd)
                Button(
                  instead != null
                      ? 'Add the files'
                      : of.why == WhyNotIn.unread
                      ? 'Add ${of.tables}'
                      : 'Add again',
                  says: of.why == WhyNotIn.unread
                      ? 'Add ${of.tables}$from'
                      : 'Add ${counted(of.files.length, 'file')}$from again',
                  isQuiet: true,
                  onPressed: onAdd,
                ),
              Button(
                'Leave out',
                says: 'Leave out ${of.said}',
                isQuiet: true,
                onPressed: () => unawaited(app.ledger.change(LeaveOut(of))),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What to do for the files that are needed in place of others, one step after the other.
class _Steps extends StatelessWidget {
  const _Steps(this.instead);
  final StatementsToGet instead;

  @override
  Widget build(BuildContext context) {
    final small = Type.small.copyWith(color: context.tones.ink2);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _step(context, 1, instead.title, [
            for (final (what, choice) in instead.choices)
              MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(what, style: TextStyle(color: small.color)),
                    ),
                    Expanded(child: Text(choice, style: Type.label)),
                  ],
                ),
              ),
            Text(instead.note, style: small),
          ]),
          _step(
            context,
            2,
            isPhone(context) ? 'Add what you downloaded' : 'Drop what you downloaded here',
            [Text('As it is. You don’t have to unzip anything.', style: small)],
          ),
        ],
      ),
    );
  }

  Widget _step(BuildContext context, int number, String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 24, child: Text('$number.', style: Type.name)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(title, style: Type.name),
              ...children,
            ],
          ),
        ),
      ],
    ),
  );
}

/// The files that the person left out, so that they are never gone without a trace.
class LeftOutList extends StatelessWidget {
  const LeftOutList(this.leftOut, {super.key});
  final List<NotIn> leftOut;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final of in leftOut)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(of.title, style: Type.name),
                    Text(
                      listedUpTo(NotInList._mostNames, of.names),
                      style: Type.small.copyWith(color: context.tones.ink3),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Button(
                'Put back',
                says: 'Put back ${of.said}',
                isQuiet: true,
                onPressed: () => unawaited(App.of(context).ledger.change(PutBack(of))),
              ),
            ],
          ),
        ),
    ],
  );
}

/// The same as a page, also long after the import that they were in.
class NotInPage extends StatelessWidget {
  const NotInPage({required this.instead, super.key});

  /// If there are none.
  final Widget instead;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: const NotInQuery(),
    builder: (context, waiting) => LedgerBuilder(
      query: const LeftOutQuery(),
      builder: (context, leftOut) =>
          waiting.isEmpty && leftOut.isEmpty ? instead : _page(context, waiting, leftOut),
    ),
  );

  Widget _page(BuildContext context, List<NotIn> waiting, List<NotIn> leftOut) {
    final app = App.of(context), count = countOfFiles(waiting);
    final isAny = waiting.isNotEmpty;
    return BelowWindowButtons(
      child: ListView(
        key: const PageStorageKey('not in'),
        padding: const EdgeInsets.fromLTRB(40, 40, 40, 80),
        children: [
          Semantics(
            header: true,
            child: Text(
              isAny
                  ? '${counted(count, 'file isn’t', 'files aren’t')} in yet'
                  : '${counted(countOfFiles(leftOut), 'file')} left out',
              style: Type.large,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 18),
            child: Text(
              isAny
                  ? 'What you see isn’t complete without ${count == 1 ? 'it' : 'them'}.'
                  : 'Nothing in them is counted, because you left them out.',
              style: type(14, color: context.tones.ink2),
            ),
          ),
          if (isAny) NotInList(waiting, onAdd: () => unawaited(chooseFiles(app))),
          if (leftOut.isNotEmpty) ...[
            if (isAny)
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: Semantics(header: true, child: Text('Left out', style: Type.heading)),
              ),
            LeftOutList(leftOut),
          ],
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: Button(
              'See the files',
              isQuiet: true,
              onPressed: () => app.places.replace(const FilesPlace()),
            ),
          ),
        ],
      ),
    );
  }
}
