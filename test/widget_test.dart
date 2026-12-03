import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:limit_push/experiment.dart';
import 'package:limit_push/frame_hud.dart';
import 'package:limit_push/main.dart';

void main() {
  for (final experiment in experiments) {
    testWidgets('${experiment.title} opens, animates and closes', (
      tester,
    ) async {
      await tester.pumpWidget(const LimitPushApp());
      await tester.tap(find.text(experiment.title));
      // Experiments animate forever, so pumpAndSettle would time out.
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(FrameHud), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(FrameHud), findsNothing);
    });
  }
}
