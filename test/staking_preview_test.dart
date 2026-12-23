import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../tool/staking_preview.dart';

void main() {
  testWidgets('Ticket settings can be reviewed and edited locally', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: StakingPreview()));
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tester.scrollUntilVisible(find.text('Auto ticket purchase'), 200);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tap('Auto ticket purchase');
    await tap('Select VSP');
    await tap('vsp2.example');
    await tester.enterText(find.byType(TextFormField), '-1');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextFormField), '2.5');
    await tester.pump();
    await tap('Save');
    expect(find.text('Confirm purchase'), findsOneWidget);
    await tap('Back');
    expect(find.text('2.5'), findsOneWidget);
    await tap('Save');
    await tap('Save preview');
    expect(find.textContaining('Balance to maintain: 2.5 DCR'), findsOneWidget);
  });
}
