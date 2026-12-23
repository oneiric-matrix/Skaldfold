import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/features/reader/reader_layout.dart';
import 'package:skaldfold/features/reader/reader_screen.dart';

void main() {
  group('reader_layout helpers', () {
    test('shouldUseDualPage requires enabled flag, tablet width, and landscape',
        () {
      expect(
        shouldUseDualPage(width: 1024, height: 768, userEnabled: true),
        isTrue,
      );
      expect(
        shouldUseDualPage(width: 1024, height: 768, userEnabled: false),
        isFalse,
      );
      expect(
        shouldUseDualPage(width: 768, height: 1024, userEnabled: true),
        isFalse,
      );
      expect(
        shouldUseDualPage(width: 600, height: 400, userEnabled: true),
        isFalse,
      );
    });

    test('buildReaderSpreads groups single and dual pages including odd tail',
        () {
      expect(buildReaderSpreads(0, dualPage: false), isEmpty);
      expect(buildReaderSpreads(3, dualPage: false), [
        [0],
        [1],
        [2],
      ]);
      expect(buildReaderSpreads(5, dualPage: true), [
        [0, 1],
        [2, 3],
        [4],
      ]);
    });

    test('spreadIndexForPage resolves and clamps safely', () {
      const spreads = [
        [0, 1],
        [2, 3],
        [4],
      ];
      expect(spreadIndexForPage(0, const []), 0);
      expect(spreadIndexForPage(3, spreads), 1);
      expect(spreadIndexForPage(-1, spreads), 0);
      expect(spreadIndexForPage(99, spreads), 2);
    });
  });

  group('ReaderScreen widget', () {
    testWidgets('single tap toggles back button overlay and LTR/RTL button',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: ReaderScreen(comicId: 'abc', pageCount: 6)),
        ),
      );

      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('LTR'), findsOneWidget);

      await tester.tap(find.text('LTR'));
      await tester.pump();
      expect(find.text('RTL'), findsOneWidget);

      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      expect(find.byType(BackButton), findsNothing);

      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      expect(find.byType(BackButton), findsOneWidget);
    });
  });
}
