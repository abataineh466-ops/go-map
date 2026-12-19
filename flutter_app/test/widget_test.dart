import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_map/main.dart';

void main() {
  testWidgets('GoMapApp builds smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const GoMapApp());
    expect(find.byType(GoMapApp), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(5));
    expect(find.text('الكل 0'), findsOneWidget);
  });
}
