import 'package:flutter_test/flutter_test.dart';
import 'package:go_map/main.dart';

void main() {
  testWidgets('GoMapApp builds smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const GoMapApp());
    expect(find.byType(GoMapApp), findsOneWidget);
  });
}
