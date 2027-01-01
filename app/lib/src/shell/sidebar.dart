import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart';

import '../app.dart';
import '../ledger/ledger_builder.dart';
import '../ledger/ledger_switcher.dart';
import '../ledger/ledgers.dart';
import '../parts/glyph.dart';
import '../parts/pressable.dart';
import '../reports/company_settings.dart';
import '../theme/sizes.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'ledger_menu.dart';
import 'places.dart';
import 'sections.dart';
import 'window.dart';

/// The screens, under the window's buttons. It is as wide as [WithSidebar] makes it.
class Sidebar extends StatelessWidget {
  const Sidebar(
    this.shell, {
    this.sections = const Sections.household(),
    this.switcher,
    this.coming,
    super.key,
  });

  /// Null before the ledger is open. Without anything in it, there is nowhere to go yet.
  final Shell? shell;

  /// Those of the ledger in [shell].
  final Sections sections;

  /// Null if there can only be one ledger.
  final LedgerSwitcher? switcher;

  /// The screen that will be open once a [switcher] has opened the ledger, so that the sidebar
  /// doesn't go empty for a moment.
  final Section? coming;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.tones.ground,
    child: WindowHandle(
      child: Container(
        // Also while nothing is in it.
        width: double.infinity,
        height: double.infinity,
        padding: EdgeInsets.fromLTRB(12, WindowButtons.below, 12, 14),
        child: switch (switcher) {
          null => _screens(context),
          final switcher => ListenableBuilder(
            listenable: switcher,
            builder: (context, _) => !switcher.isMany
                ? _screens(context)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      LedgerMenu(switcher, onSettings: _settingsIn(context)),
                      Expanded(child: _screens(context)),
                    ],
                  ),
          ),
        },
      ),
    ),
  );

  /// Null unless a business is open that has something in its ledger.
  VoidCallback? _settingsIn(BuildContext context) => switch (shell) {
    Shell(isCompany: true, isEmpty: false) => () => unawaited(
      showCompanySettings(context, App.of(context)),
    ),
    _ => null,
  };

  Widget _screens(BuildContext context) => switch (shell) {
    null when coming != null && (switcher?.isMany ?? false) && !switcher!.isNew => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _spacing,
      children: _comingRows(
        switcher!.current.kind == LedgerKind.company
            ? const Sections.company()
            : const Sections.household(),
      ),
    ),
    null => const SizedBox.shrink(),
    Shell(isEmpty: true) => _column(
      context,
      const [],
      foot: App.of(context).sharing?.isAwaiting ?? false ? null : 'Your first import',
    ),
    _ => LedgerBuilder(
      query: const ToReviewQuery(),
      waiting: _sections(context, const {}),
      builder: _sections,
    ),
  };

  /// Those at the bottom come once the ledger is open, because more can be below them.
  List<Widget> _comingRows(Sections sections) => _grouped(
    sections,
    (section) => ExcludeSemantics(child: _SectionRow(section, isOpen: section == coming)),
  );

  Widget _sections(BuildContext context, Map<Month, int> toReview) {
    // Of all months, which is the number that the overview says too.
    final all = toReview.values.fold(0, (sum, count) => sum + count);
    return _column(
      context,
      _grouped(
        sections,
        (section) => section == Section.files
            ? LedgerBuilder(
                query: const HasRereadQuery(),
                waiting: const _SectionButton(Section.files),
                builder: (context, isReread) =>
                    _SectionButton(Section.files, mark: isReread ? 'some read again' : null),
              )
            : _SectionButton(section, count: section == Section.review && all > 0 ? all : null),
      ),
    );
  }

  /// A [row] for each screen, for a column with [_spacing]. Between two groups there are 14.
  static List<Widget> _grouped(Sections sections, Widget Function(Section) row) => [
    for (final (i, group) in sections.groups.indexed) ...[
      if (i > 0) const SizedBox(height: 14 - 2 * _spacing),
      for (final section in group) row(section),
    ],
  ];

  /// Between two rows.
  static const _spacing = 2.0;

  Widget _column(BuildContext context, List<Widget> sections, {String? foot}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: _spacing,
    children: [
      ...sections,
      const Spacer(),
      if (switcher?.next case final next?)
        Padding(
          padding: const EdgeInsets.all(10),
          child: Semantics(
            liveRegion: true,
            child: Text(
              '${next.title} opens when this import is done',
              style: Type.small.copyWith(color: context.tones.ink2),
            ),
          ),
        ),
      if (foot != null)
        Padding(
          padding: const EdgeInsets.all(10),
          child: IgnorePointer(
            child: Text(foot, style: Type.small.copyWith(color: context.tones.ink3)),
          ),
        ),
      if (sections.isNotEmpty)
        for (final section in this.sections.foot)
          _SectionButton(section, title: this.sections.titleOf(section)),
      if (App.of(context).sharing case final sharing? when sections.isNotEmpty)
        ListenableBuilder(
          listenable: sharing,
          // Nothing else says so elsewhere, and a phone that was removed can still have the key.
          builder: (context, _) => _SectionButton(
            Section.devices,
            mark: sharing.trouble != null || sharing.keepsOldKey ? 'needs you' : null,
          ),
        ),
      if (App.of(context).agents case final agents? when sections.isNotEmpty)
        ListenableBuilder(
          listenable: agents,
          builder: (context, _) =>
              _SectionButton(Section.agents, mark: agents.trouble != null ? 'needs you' : null),
        ),
    ],
  );
}

class _SectionButton extends StatelessWidget {
  const _SectionButton(this.section, {this.title, this.count, this.mark});
  final Section section;

  /// What it is called here, if that isn't the usual title.
  final String? title;
  final int? count;

  /// What VoiceOver says of the dot beside it, such as that the app read files again by itself and
  /// nobody has seen that yet. Null without one.
  final String? mark;

  @override
  Widget build(BuildContext context) {
    final places = App.of(context).places, count = this.count;
    return ListenableBuilder(
      listenable: places,
      builder: (context, _) {
        final isOpen = places.section == section;
        return Pressable(
          onPressed: () => places.show(section),
          isSelected: isOpen,
          label: [
            title ?? section.title,
            if (count != null) counted(count, 'question'),
            ?mark,
          ].join(', '),
          radius: Sizes.rowRadius,
          builder: (context, state) => _SectionRow(
            section,
            title: title,
            isOpen: isOpen,
            isHovered: state.isHovered,
            count: count,
            isMarked: mark != null,
          ),
        );
      },
    );
  }
}

class _SectionRow extends StatelessWidget {
  const _SectionRow(
    this.section, {
    this.title,
    required this.isOpen,
    this.isHovered = false,
    this.count,
    this.isMarked = false,
  });
  final Section section;
  final String? title;
  final bool isOpen, isHovered, isMarked;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, color = isOpen || isHovered ? tones.ink : tones.ink2;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isOpen ? tones.open : null,
        borderRadius: BorderRadius.circular(Sizes.rowRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          spacing: 10,
          children: [
            GlyphIcon(section.glyph, color: color),
            Expanded(
              child: Text(
                title ?? section.title,
                style: type(13, weight: isOpen ? 600 : 530, color: color),
              ),
            ),
            if (count != null) Text('$count', style: type(13, weight: 620, color: color)),
            if (isMarked)
              DecoratedBox(
                decoration: BoxDecoration(color: tones.lead, shape: BoxShape.circle),
                child: const SizedBox.square(dimension: 7),
              ),
          ],
        ),
      ),
    );
  }
}
