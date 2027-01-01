import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pursefolk/src/shell/sidebar.dart';

import 'support.dart';

/// All that can be read on the screen, and all that a screen reader says, but for what is typed.
List<String> wordsOn(WidgetTester tester) {
  final said = <String>[];
  void visit(SemanticsNode node) {
    final SemanticsData(:label, :value, :hint, :tooltip, :increasedValue, :decreasedValue) = node
        .getSemanticsData();
    final isField = node.getSemanticsData().flagsCollection.isTextField;
    said.addAll([label, if (!isField) value, hint, tooltip, increasedValue, decreasedValue]);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  if (tester.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode case final root?) {
    visit(root);
  }
  for (final view in tester.binding.renderViews) {
    if (view.owner?.semanticsOwner?.rootSemanticsNode case final root?) visit(root);
  }
  return [
    for (final element in find.byType(RichText).evaluate())
      if (element.findAncestorWidgetOfExactType<EditableText>() == null &&
          // How much there is to review.
          element.findAncestorWidgetOfExactType<Sidebar>() == null)
        (element.widget as RichText).text.toPlainText(includePlaceholders: false),
    for (final element in find.byType(Tooltip).evaluate()) ?(element.widget as Tooltip).message,
    ...said,
  ].where((text) => text.trim().isNotEmpty).toList();
}

/// Those of [words] with a number that nothing says is no amount: a day, a year, a count and such.
Set<String> amountsIn(Iterable<String> words) => {
  for (final text in words)
    if (text.replaceAll(_noAmount, '').contains(RegExp(r'\d'))) text,
};

const _month =
    '(?:January|February|March|April|May|June|July|August|September|October|November|'
    'December|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sept?|Oct|Nov|Dec)';
final _noAmount = RegExp(
  '\\b(?:\\d{1,2}(?:st|nd|rd|th)? )?$_month(?: 20[23]\\d)?\\b'
  r'|\b20[23]\d\b(?![,.]\d)'
  r'|[+−]?\d+(?:\.\d+)? ?%'
  // The end of an account number.
  r'|•••• \d{4}\b'
  // Numbers of accounts, as banks write them.
  r'|\b\d{3}-\d{6}-\d+\b|\b\d{7,}\b|\bOCBC 360\b'
  // Files of the demo, and where something is in them.
  r'|\b[a-z]+(?:-[a-z]+)*-20\d\d-\d\d\.(?:csv|pdf|xls)\b|\b[Pp]age \d+\b|\b[Ll]ine \d+\b'
  // What everybody knows: the rates of the demo.
  r'|S\$0\.0086957|S\$1\.3514'
  // The key that hides the sidebar on Linux.
  r'|\bF9\b'
  // How far back to look, and what to search for.
  r'|\b[135]Y\b|“over 100”'
  r'|\b\d+ (?:to review|new rows?|rows?|transactions?|transfers?|months?|years?|files?|accounts?|'
  r'days?|times?|questions?|guesses|prices?|suggested categories|suggestions|more|are|proven|not proven|pairs|gaps?|lines|things|of them|categories|payments|bank files)\b'
  r'|\b(?:these|all) \d+\b|\b\d+ of \d+ months\b|\b\d+ points wide\b|\bat \d{1,2}:\d\d\b',
);
