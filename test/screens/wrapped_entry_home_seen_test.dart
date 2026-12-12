import 'package:cadenza/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/wrapped_entry_harness.dart';

void main() {
  testWidgets('seen: no auto-open, banner still opens Wrapped', (tester) async {
    final c = await pumpWrappedEntry(
      tester,
      const HomeScreen(),
      seenYear: 2026,
    );
    c.setStats(wrappedTestStats());
    await tester.pumpAndSettle();
    expect(find.text('wrapped-open'), findsNothing);
    expect(find.byKey(const Key('wrapped-banner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('wrapped-banner')));
    await tester.pumpAndSettle();
    expect(find.text('wrapped-open'), findsOneWidget);
  });
}
