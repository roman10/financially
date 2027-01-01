import '../../test/investments_support.dart';
import '../../test/support.dart';
import 'scene.dart';

Future<void> _portfolio(WidgetTester tester, App app) async {
  await app.ledger.change(const AddPortfolio());
  app.toasts.dismiss();
  await tester.pumpAndSettle();
}

Future<void> _move(WidgetTester tester, App app) async {
  await _portfolio(tester, app);
  await tester.ensureVisible(find.text('Add a move to another account'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Add a move to another account'));
  await tester.pumpAndSettle();
}

const investments = [
  Scene('investments', InvestmentsPlace()),
  Scene('investments-open', InvestmentsPlace(code: 'SGX-KTE')),
  Scene(
    'investments-many',
    InvestmentsPlace(code: 'KITE'),
    act: _portfolio,
    ledger: 'empty',
  ),
  Scene(
    'investments-move',
    InvestmentsPlace(code: 'KITE'),
    act: _move,
    ledger: 'empty',
  ),
  Scene('investments-empty', InvestmentsPlace(), ledger: 'empty'),
];
