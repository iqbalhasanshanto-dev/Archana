import 'package:arcana/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('ArcanaApp boots cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(const ArcanaApp());
    expect(find.text('Arcana Vault Core'), findsOneWidget);
  });
}
