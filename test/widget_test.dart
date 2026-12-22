import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/app.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';

void main() {
  testWidgets('App starts in dark mode on Home with Rescan and missing comic',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SkaldfoldApp()));
    await tester.pumpAndSettle();

    expect(find.text('SKALDFOLD'), findsOneWidget);
    expect(find.text('Currently Reading'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Rescan'), findsOneWidget);
    expect(find.text('MISSING'), findsOneWidget);

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.themeMode, ThemeMode.dark);
  });

  testWidgets('Missing ComicCard ignores tap and long-press', (tester) async {
    var tapped = false;
    var longPressed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 140,
            height: 200,
            child: ComicCard(
              title: 'Hollow Creek',
              progress: 0.4,
              isMissing: true,
              onTap: () => tapped = true,
              onLongPress: () => longPressed = true,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Hollow Creek'), warnIfMissed: false);
    await tester.longPress(find.text('Hollow Creek'), warnIfMissed: false);
    expect(tapped, isFalse);
    expect(longPressed, isFalse);
  });

  testWidgets('Settings toggles dark/light mode', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SkaldfoldApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Dark Mode'), findsOneWidget);
    expect(find.text('Dark (Default)'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.text('Light'), findsOneWidget);
  });
}
