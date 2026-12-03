// Widget-level checks that the InteractiveViewer is actually wired to pan the cover-fit crop.
// The resize / anchor geometry is covered separately and without a widget in mirror_fit_test.dart.
//
// Run with:  flutter test --dart-define=DEMO_IMAGE=true
// The demo-image path skips the camera; the InteractiveViewer wiring under test is the same one
// the live camera path uses. Without the flag these tests skip rather than fail.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:camera_mirror/main.dart';

const bool _skip = !bool.fromEnvironment('DEMO_IMAGE');

TransformationController _controllerOf(WidgetTester tester) => tester
    .widget<InteractiveViewer>(find.byType(InteractiveViewer))
    .transformationController!;

Future<void> _pumpAt(WidgetTester tester, Size logicalSize) async {
  tester.view.physicalSize = logicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MirrorApp());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('narrow window: the cropped-off sides pan at rest, no zoom needed', (tester) async {
    await _pumpAt(tester, const Size(600, 1000)); // portrait -> hard horizontal crop

    final controller = _controllerOf(tester);
    final before = controller.value.clone();

    await tester.drag(find.byType(InteractiveViewer), const Offset(-200, 0));
    await tester.pumpAndSettle();

    final after = controller.value;
    expect((after.storage[12] - before.storage[12]).abs(), greaterThan(1.0),
        reason: 'a horizontal drag at rest should pan the crop');
    expect((after.storage[13] - before.storage[13]).abs(), lessThan(0.5),
        reason: 'a horizontal drag should not move vertically');
  }, skip: _skip);

  testWidgets('16:9 window: nothing is cropped, so a drag at rest is a no-op', (tester) async {
    await _pumpAt(tester, const Size(1600, 900));

    final controller = _controllerOf(tester);
    final before = controller.value.clone();

    await tester.drag(find.byType(InteractiveViewer), const Offset(-200, -120));
    await tester.pumpAndSettle();

    expect(controller.value, equals(before), reason: 'no crop -> no pan slack');
  }, skip: _skip);
}
