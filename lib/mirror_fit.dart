import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Matrix4, Size;

/// Pure geometry for placing the fixed reference canvas inside the live window.
///
/// The preview always draws into a fixed [canvas] (16:9, so a 16:9 window crops nothing). A
/// matrix maps that canvas into the real window: at rest a BoxFit.cover fit ([coverMatrix]);
/// pan and pinch-zoom ride on top of the same matrix. [fitMatrix] re-settles it when the
/// window changes shape, keeping whatever canvas point was under the viewport centre pinned
/// there -- the image centre before any pan, the panned-to point after one.
///
/// Split out from the widget so it can be exercised without a camera or a running app.
class MirrorFit {
  MirrorFit._();

  /// The fixed reference canvas the preview draws into.
  static const Size canvas = Size(1600, 900);

  /// Highest zoom, as a multiple of the cover scale that already fills the window.
  static const double maxZoomFactor = 6.0;

  /// Smallest uniform scale that makes [canvas] cover [viewport] with no letterbox.
  static double coverScaleFor(Size viewport) => math.max(
        viewport.width / canvas.width,
        viewport.height / canvas.height,
      );

  /// Canvas -> viewport: fill [viewport] edge-to-edge, the cropped overflow split evenly.
  static Matrix4 coverMatrix(Size viewport) {
    final scale = coverScaleFor(viewport);
    return Matrix4.identity()
      ..translate((viewport.width - canvas.width * scale) / 2,
          (viewport.height - canvas.height * scale) / 2)
      ..scale(scale);
  }

  /// The canvas point currently shown at the centre of [viewport] under [m].
  static ({double x, double y}) focusOf(Matrix4 m, Size viewport) {
    final scale = m.getMaxScaleOnAxis();
    return (
      x: (viewport.width / 2 - m.storage[12]) / scale,
      y: (viewport.height / 2 - m.storage[13]) / scale,
    );
  }

  /// Re-fit [current] (fitted to [oldViewport]) to [newViewport], keeping the canvas point that
  /// was under the old viewport centre pinned to the new viewport centre.
  ///
  /// Not zoomed in past the old cover fit -> scale follows the new cover fit (so the default
  /// resize anchor is the centre of the view). Zoomed in -> the user's scale is kept, only
  /// clamped up to the new cover (never below -- that would letterbox) and down to max zoom.
  /// Translation is finally clamped so no viewport edge runs off the canvas.
  static Matrix4 fitMatrix(Matrix4 current, Size newViewport, Size oldViewport) {
    if (oldViewport.isEmpty) return coverMatrix(newViewport);
    final oldScale = current.getMaxScaleOnAxis();
    if (oldScale <= 0) return coverMatrix(newViewport);

    final oldCover = coverScaleFor(oldViewport);
    final newCover = coverScaleFor(newViewport);
    final zoomedIn = oldScale > oldCover * 1.01;
    final scale = zoomedIn
        ? oldScale.clamp(newCover, newCover * maxZoomFactor).toDouble()
        : newCover;

    final focus = focusOf(current, oldViewport);
    double tx = newViewport.width / 2 - focus.x * scale;
    double ty = newViewport.height / 2 - focus.y * scale;
    final contentW = canvas.width * scale;
    final contentH = canvas.height * scale;
    tx = tx.clamp(newViewport.width - contentW, 0.0).toDouble();
    ty = ty.clamp(newViewport.height - contentH, 0.0).toDouble();
    return Matrix4.identity()
      ..translate(tx, ty)
      ..scale(scale);
  }
}
