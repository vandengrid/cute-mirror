// Unit tests for MirrorFit -- the pure geometry behind the mirror preview's cover fit and its
// re-fit across window resizes. No widgets, no camera, no build flag: just matrices.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:camera_mirror/mirror_fit.dart';

Matrix4 _scaledAt(double scale, double tx, double ty) =>
    Matrix4.identity()..translate(tx, ty)..scale(scale);

/// Fails if the canvas transformed by [m] leaves any edge of [vp] uncovered.
void _expectCovers(Matrix4 m, Size vp) {
  final s = m.getMaxScaleOnAxis();
  const eps = 0.5;
  expect(m.storage[12], lessThanOrEqualTo(eps), reason: 'left edge exposed');
  expect(m.storage[13], lessThanOrEqualTo(eps), reason: 'top edge exposed');
  expect(m.storage[12] + MirrorFit.canvas.width * s,
      greaterThanOrEqualTo(vp.width - eps),
      reason: 'right edge exposed');
  expect(m.storage[13] + MirrorFit.canvas.height * s,
      greaterThanOrEqualTo(vp.height - eps),
      reason: 'bottom edge exposed');
}

void main() {
  const canvasCentre = Offset(800, 450); // MirrorFit.canvas / 2

  group('coverScaleFor', () {
    test('16:9 window needs no upscaling; off-16:9 is driven by the tighter axis', () {
      expect(MirrorFit.coverScaleFor(const Size(1600, 900)), closeTo(1.0, 1e-9));
      expect(MirrorFit.coverScaleFor(const Size(800, 900)), closeTo(1.0, 1e-9)); // height
      expect(MirrorFit.coverScaleFor(const Size(3200, 900)), closeTo(2.0, 1e-9)); // width
    });
  });

  group('coverMatrix', () {
    test('centres the image and covers every edge', () {
      for (final vp in const [Size(1600, 900), Size(600, 1000), Size(3200, 800)]) {
        final m = MirrorFit.coverMatrix(vp);
        final f = MirrorFit.focusOf(m, vp);
        expect(f.x, closeTo(canvasCentre.dx, 0.01), reason: '$vp');
        expect(f.y, closeTo(canvasCentre.dy, 0.01), reason: '$vp');
        _expectCovers(m, vp);
      }
    });
  });

  group('fitMatrix', () {
    test('an empty old viewport just yields the cover fit', () {
      const vp = Size(1000, 700);
      expect(
        MirrorFit.fitMatrix(Matrix4.identity(), vp, Size.zero).storage,
        MirrorFit.coverMatrix(vp).storage,
      );
    });

    test('resize with no pan keeps the image centre on the viewport centre', () {
      const oldVp = Size(1400, 900);
      const newVp = Size(700, 1200);
      final fitted = MirrorFit.fitMatrix(MirrorFit.coverMatrix(oldVp), newVp, oldVp);

      final f = MirrorFit.focusOf(fitted, newVp);
      expect(f.x, closeTo(canvasCentre.dx, 0.5));
      expect(f.y, closeTo(canvasCentre.dy, 0.5));
      expect(fitted.getMaxScaleOnAxis(),
          closeTo(MirrorFit.coverScaleFor(newVp), 1e-9),
          reason: 'not zoomed -> scale follows the new cover fit');
      _expectCovers(fitted, newVp);
    });

    test('resize after a pan sticks to the point the pan brought to the middle', () {
      const oldVp = Size(700, 1200); // portrait -> horizontal crop, pannable
      final cover = MirrorFit.coverMatrix(oldVp);
      // pan left 150 viewport px: InteractiveViewer just subtracts from the x translation
      final panned = cover.clone()..storage[12] = cover.storage[12] - 150;
      final panFocus = MirrorFit.focusOf(panned, oldVp);
      expect((panFocus.x - canvasCentre.dx).abs(), greaterThan(20),
          reason: 'sanity: the pan moved the focus off centre');

      const newVp = Size(1000, 1100);
      final fitted = MirrorFit.fitMatrix(panned, newVp, oldVp);
      final f = MirrorFit.focusOf(fitted, newVp);
      expect(f.x, closeTo(panFocus.x, 0.5));
      expect(f.y, closeTo(panFocus.y, 0.5));
      _expectCovers(fitted, newVp);
    });

    test('resize while zoomed in keeps both the zoom and the centred point', () {
      const oldVp = Size(1600, 900);
      final zoomed = _scaledAt(2.0, -400, -300); // focus (600, 375) at 2x
      final zoomFocus = MirrorFit.focusOf(zoomed, oldVp);

      const newVp = Size(900, 1200);
      final fitted = MirrorFit.fitMatrix(zoomed, newVp, oldVp);
      expect(fitted.getMaxScaleOnAxis(), closeTo(2.0, 1e-9),
          reason: 'the user zoom is preserved across the resize');
      final f = MirrorFit.focusOf(fitted, newVp);
      expect(f.x, closeTo(zoomFocus.x, 0.5));
      expect(f.y, closeTo(zoomFocus.y, 0.5));
      _expectCovers(fitted, newVp);
    });

    test('growing the window past the zoom level bumps scale up to cover (no letterbox)', () {
      const oldVp = Size(1600, 900);
      final barelyZoomed = _scaledAt(1.05, -40, -22.5);
      const newVp = Size(3200, 900); // cover 2.0, above the 1.05 zoom
      final fitted = MirrorFit.fitMatrix(barelyZoomed, newVp, oldVp);
      expect(fitted.getMaxScaleOnAxis(), greaterThanOrEqualTo(2.0 - 1e-9));
      _expectCovers(fitted, newVp);
    });

    test('a focus panned near the edge is clamped back, still no exposed edge', () {
      const oldVp = Size(700, 1200);
      final cover = MirrorFit.coverMatrix(oldVp);
      // pan hard right, close to the canvas edge
      final panned = cover.clone()..storage[12] = cover.storage[12] - 650;
      const newVp = Size(1600, 900); // 16:9 -> no horizontal slack at all
      final fitted = MirrorFit.fitMatrix(panned, newVp, oldVp);
      _expectCovers(fitted, newVp);
    });
  });
}
