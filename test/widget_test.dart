import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/main.dart';

void main() {
  testWidgets('shows initialization error screen when initError is set', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp(initError: 'forced init error'));

    expect(find.text('App Initialization Failed'), findsOneWidget);
    expect(find.textContaining('forced init error'), findsOneWidget);
  });
}
