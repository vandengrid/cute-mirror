import 'package:camera/camera.dart';
import 'package:camera_macos/camera_macos.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'mirror_fit.dart';

/// Simple live camera preview with a mirror / not-mirror toggle.
/// Grabs the first available camera, shows the feed immediately, and lets
/// you flip it horizontally on demand — a plain "look in the mirror" app.
List<CameraDescription> _cameras = [];

// Store-screenshot seeding: with --dart-define=DEMO_IMAGE=true, the preview shows a bundled
// still image instead of the live camera, so real marketing screenshots can be captured
// without a camera in front of anything. Off by default and const, so a normal build (no
// dart-defines) tree-shakes every demo branch away entirely -- zero footprint in the app users
// actually get. --dart-define=DEMO_MIRRORED / DEMO_ZOOMED set the initial toggle states so each
// store-screenshot state (as-is / mirrored / zoomed) can be captured without clicking through
// the UI between builds. See tools/make_demo_screenshots.ps1.
const bool _kDemoImage = bool.fromEnvironment('DEMO_IMAGE', defaultValue: false);
const bool _kDemoMirrored = bool.fromEnvironment('DEMO_MIRRORED', defaultValue: false);
const bool _kDemoZoomed = bool.fromEnvironment('DEMO_ZOOMED', defaultValue: false);
const String _kDemoAsset = 'assets/demo/reflection.jpg';

// Zoom pivot for DEMO_ZOOMED, in _virtualCanvas units -- the demo photo's face position (measured
// directly against assets/demo/reflection.jpg, ~(805,215) of its 1672x941 pixels, scaled into the
// 1600x900 canvas). Specific to this one photo, not meant to be reusable. Assumes DEMO_MIRRORED is
// false: the pivot is in pre-mirror canvas space, and the mirror flip happens inside this
// transform's own child, so combining DEMO_ZOOMED=true with DEMO_MIRRORED=true would pivot around
// the wrong (unflipped) side -- not a combination any of the three real states uses.
const double _kDemoFaceX = 770;
// Biased down from the face's true ~205 measured center: at zoom 1.8, centering the pivot needs
// >= 450/1.8 = 250 units of headroom above it within the 900-tall canvas, or the top of the
// zoomed view runs off the photo's own top edge into the (black) Scaffold background behind it.
// 260 keeps a small real-content margin above that minimum.
const double _kDemoFaceY = 260;
const double _kDemoZoomFactor = 1.8;

// Extra pure pan, in _virtualCanvas units, for the rare crop that needs a nudge independent of
// zoom -- e.g. Android's portrait crop initially cut into the ponytail on the right; negative
// DEMO_PAN_X shifts the content left, revealing more of the right side. 0 (identity) elsewhere.
// int, not double -- dart-define's const environment constructors only exist for bool/int/String.
const int _kDemoPanX = int.fromEnvironment('DEMO_PAN_X', defaultValue: 0);
const int _kDemoPanY = int.fromEnvironment('DEMO_PAN_Y', defaultValue: 0);

// The camera package has no macOS implementation, so the native Mac app uses camera_macos
// instead (its own view starts the camera); everywhere else stays on the camera package.
bool get _onMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Demo mode never touches the camera -- skip the permission prompt/enumeration entirely so it
  // can't cover the window or block startup while a screenshot capture is waiting on it.
  if (!_kDemoImage && !_onMacOS) {
    _cameras = await availableCameras();
  }
  runApp(const MirrorApp());
}

class MirrorApp extends StatelessWidget {
  const MirrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cute Mirror',
      debugShowCheckedModeBanner: false,
      // Material 3's fromSeed() picks a deep, saturated tone for `primary` regardless
      // of how pale the seed is (it optimizes for contrast against white text) -- that
      // read as "too dark" next to the actually-pastel icon. So: seed for the rest of
      // the palette, then pin primary to the icon's exact pastel pink (#FCD5D2) with
      // its own dark-brown outline colour (#3C140A) as the readable "on" colour --
      // same two colours the icon itself is built from.
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFCD5D2)).copyWith(
          primary: const Color(0xFFFCD5D2),
          onPrimary: const Color(0xFF3C140A),
          primaryContainer: const Color(0xFFFCD5D2),
          onPrimaryContainer: const Color(0xFF3C140A),
        ),
      ),
      home: const MirrorPage(),
    );
  }
}

class MirrorPage extends StatefulWidget {
  const MirrorPage({super.key});

  @override
  State<MirrorPage> createState() => _MirrorPageState();
}

class _MirrorPageState extends State<MirrorPage> with WidgetsBindingObserver {
  // The InteractiveViewer's child always occupies this fixed canvas, so the mirror flip and the
  // camera preview keep one stable coordinate space no matter how the window is resized. The
  // zoom/pan matrix (see MirrorFit) maps it into the live window: at rest a BoxFit.cover fit,
  // with any pan and pinch-zoom riding on the same matrix — so panning a hard crop works
  // without first zooming in. 16:9 matches most webcams, so a 16:9 window crops nothing.
  static const Size _virtualCanvas = MirrorFit.canvas;

  CameraController? _controller;
  Future<void>? _initFuture;
  bool _mirrored = true; // default: behave like an actual mirror
  String? _error;

  final TransformationController _zoomController = TransformationController();
  bool _isZoomed = false;

  // Window size the zoom matrix is currently fitted to, and the cover scale for it. Size.zero
  // until the first layout — the cue to apply the initial cover fit.
  Size _fittedViewport = Size.zero;
  double _coverScale = 1.0;

  @override
  void initState() {
    super.initState();
    _zoomController.addListener(_onZoomChanged);
    WidgetsBinding.instance.addObserver(this);

    if (_kDemoImage) {
      _mirrored = _kDemoMirrored;
      _initFuture = Future.value();
      // The demo transform is (re)applied from the LayoutBuilder below, once the window size is
      // known -- _coverMatrix needs it.
      return;
    }

    if (_onMacOS) {
      _initFuture = Future.value();
      return;
    }

    if (_cameras.isEmpty) {
      _error = 'No camera found.';
      return;
    }
    _startCamera();
  }

  // A mirror should default to the selfie camera, not whichever one the platform lists first
  // (on Android that's the back/main camera).
  //
  // On web this front-facing check alone doesn't do much: desktop/laptop webcams (and virtual
  // cameras) essentially never report a `facingMode`, so browsers can't tag them `front` at all --
  // camera_web reports them as CameraLensDirection.external, and this firstWhere silently falls
  // through to _cameras.first every time on desktop. That's fine when there's only one real
  // camera, but becomes a real bug the moment a *virtual* camera is also present (e.g. Windows
  // Phone Link's "Windows Virtual Camera", OBS Virtual Camera) -- browsers don't guarantee device
  // enumeration order is stable across page loads, so .first can silently be the inactive virtual
  // device on one load and the real webcam on the next. Symptom: camera preview works instantly,
  // or takes 5+ seconds, or shows nothing with no camera LED at all -- purely depending on which
  // device won the enumeration-order coin flip that load. So: prefer front-facing (correct on
  // mobile, where facingMode is actually reported), then among the rest actively avoid anything
  // whose label says it's virtual, and only fall back to the literal first entry if every option
  // looks virtual.
  CameraDescription get _selfieCamera {
    final front = _cameras.where((c) => c.lensDirection == CameraLensDirection.front);
    if (front.isNotEmpty) return front.first;

    bool looksVirtual(CameraDescription c) => c.name.toLowerCase().contains('virtual');
    final real = _cameras.where((c) => !looksVirtual(c));
    if (real.isNotEmpty) return real.first;

    return _cameras.first;
  }

  void _startCamera() {
    _controller = CameraController(_selfieCamera, ResolutionPreset.high, enableAudio: false);
    _initFuture = _controller!.initialize();
  }

  // Web's getUserMedia() is noticeably flakier than native camera init -- cold hardware startup,
  // another tab/app briefly holding the device, or a transient permission hiccup can all make
  // CameraController.initialize()'s future complete with an error instead of resolving. A plain
  // FutureBuilder still reports ConnectionState.done for an errored future, so without checking
  // snapshot.hasError explicitly, the code below would silently try to build CameraPreview on a
  // controller that never actually initialized -- exactly the "sometimes just doesn't work, no
  // error shown" symptom. Retrying re-creates the controller from scratch rather than re-awaiting
  // the same failed future, since a fresh CameraController is what actually re-triggers
  // getUserMedia().
  void _retryCamera() {
    _controller?.dispose();
    setState(_startCamera);
  }

  void _applyDemoTransform() {
    // Zoom (when DEMO_ZOOMED) pivots around the photo's face position and re-centers that pivot
    // to the canvas's own center; DEMO_PAN_X/Y adds a plain shift on top (or alone, when zoom is
    // 1.0) for a one-off crop nudge -- see the constants' doc comments above. That much is in
    // canvas space; composing it under _coverMatrix then maps the canvas into the window exactly
    // as the old outer FittedBox(BoxFit.cover) did, so every demo screenshot is byte-for-byte
    // unchanged.
    final zoom = _kDemoZoomed ? _kDemoZoomFactor : 1.0;
    final pivotX = _kDemoZoomed ? _kDemoFaceX : _virtualCanvas.width / 2;
    final pivotY = _kDemoZoomed ? _kDemoFaceY : _virtualCanvas.height / 2;
    final cx = _virtualCanvas.width / 2 + _kDemoPanX;
    final cy = _virtualCanvas.height / 2 + _kDemoPanY;
    final demo = Matrix4.identity()
      ..translate(cx, cy)
      ..scale(zoom)
      ..translate(-pivotX, -pivotY);
    _zoomController.value = MirrorFit.coverMatrix(_fittedViewport).multiplied(demo);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  // The window resized. Re-fit here -- before the next frame builds -- so the content stays
  // anchored on the viewport centre instead of drifting toward a corner for a frame while a
  // post-frame callback catches up. (Reading MediaQuery here would give the pre-resize size; the
  // FlutterView already carries the new one.) The LayoutBuilder below still reconciles the exact
  // laid-out size afterwards.
  @override
  void didChangeMetrics() {
    if (_kDemoImage || _fittedViewport.isEmpty) return;
    final next = _currentViewport();
    if (next == null || next == _fittedViewport) return;
    final previous = _fittedViewport;
    _fittedViewport = next;
    _coverScale = MirrorFit.coverScaleFor(next);
    _zoomController.value = MirrorFit.fitMatrix(_zoomController.value, next, previous);
    _onZoomChanged();
  }

  // This widget's viewport in logical pixels: the FlutterView minus the padding SafeArea eats
  // (zero on desktop). Null before the first build, when there's no View to read.
  Size? _currentViewport() {
    final view = View.maybeOf(context);
    if (view == null || view.devicePixelRatio <= 0) return null;
    final dpr = view.devicePixelRatio;
    final pad = view.viewPadding;
    final w = view.physicalSize.width / dpr - (pad.left + pad.right) / dpr;
    final h = view.physicalSize.height / dpr - (pad.top + pad.bottom) / dpr;
    return (w <= 0 || h <= 0) ? null : Size(w, h);
  }

  void _onZoomChanged() {
    final zoomed =
        _zoomController.value.getMaxScaleOnAxis() > _coverScale * 1.01;
    if (zoomed != _isZoomed) setState(() => _isZoomed = zoomed);
  }

  void _toggleMirror() => setState(() => _mirrored = !_mirrored);

  // The camera plugins already mirror the selfie preview themselves: camera_windows mirrors every
  // frame in software, camera_web flips any non-back camera (so every desktop webcam), and the
  // Android/iOS plugins mirror the front lens. _mirrored describes what the user sees, so the
  // preview is flipped only when that differs from what arrives. The demo photo arrives as-is.
  bool get _previewArrivesMirrored {
    if (_kDemoImage) return false;
    if (_onMacOS) return true; // CameraMacOSView mirrors by default (isVideoMirrored: true)
    final lens = _controller?.description.lensDirection;
    if (kIsWeb) return lens != CameraLensDirection.back;
    if (defaultTargetPlatform == TargetPlatform.windows) return true;
    return lens == CameraLensDirection.front;
  }

  // Back to the resting cover fit (un-zoomed, pan re-centred), not raw identity -- identity would
  // now mean "canvas at 1:1", which is smaller than the window and would letterbox.
  void _resetZoom() {
    if (_fittedViewport.isEmpty) return;
    _zoomController.value = MirrorFit.coverMatrix(_fittedViewport);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _error != null
            ? Center(child: Text(_error!, style: const TextStyle(color: Colors.white)))
            : FutureBuilder<void>(
                future: _initFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            "Couldn't start the camera.",
                            style: TextStyle(color: Colors.white),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _retryCamera,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    );
                  }
                  return Stack(
                    children: [
                      // Mouse wheel (desktop) zooms relative to the pointer via
                      // trackpadScrollCausesScale; pinch (touch/mobile) zooms relative to the
                      // pinch focal point — both are built into InteractiveViewer, no manual
                      // focal-point math needed.
                      //
                      // The InteractiveViewer covers the *real* window itself (constrained: false,
                      // its child the fixed _virtualCanvas SizedBox, and a cover-fit matrix from
                      // MirrorFit) — rather than an outer FittedBox doing the crop somewhere the
                      // viewer can't see. With boundaryMargin zero the pan boundary is the canvas
                      // edge, so whatever the cover fit crops off the sides (or top / bottom) on
                      // an off-16:9 window is reachable by panning at rest, with no need to zoom
                      // in first. didChangeMetrics re-settles the matrix the instant the window
                      // resizes (keeping the viewport-centre point fixed); this LayoutBuilder
                      // reconciles the exact laid-out size and does the first fit.
                      Positioned.fill(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final viewport = constraints.biggest;
                            if (viewport.isEmpty) return const SizedBox.shrink();
                            final coverScale = MirrorFit.coverScaleFor(viewport);

                            if (viewport != _fittedViewport) {
                              // Fit (or re-fit) the zoom matrix to this window size after the
                              // frame — can't touch the controller or call setState mid-layout.
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (!mounted || _fittedViewport == viewport) return;
                                final previousViewport = _fittedViewport;
                                setState(() {
                                  _fittedViewport = viewport;
                                  _coverScale = coverScale;
                                });
                                if (_kDemoImage) {
                                  _applyDemoTransform();
                                } else {
                                  _zoomController.value = MirrorFit.fitMatrix(
                                      _zoomController.value, viewport, previousViewport);
                                }
                                _onZoomChanged();
                              });
                            }

                            // Until the first fit lands, show the black scaffold rather than a
                            // one-frame letterboxed preview.
                            if (_fittedViewport == Size.zero) {
                              return const SizedBox.shrink();
                            }

                            return InteractiveViewer(
                              transformationController: _zoomController,
                              constrained: false,
                              minScale: coverScale,
                              maxScale: coverScale * MirrorFit.maxZoomFactor,
                              boundaryMargin: EdgeInsets.zero,
                              trackpadScrollCausesScale: true,
                              child: SizedBox(
                                width: _virtualCanvas.width,
                                height: _virtualCanvas.height,
                                child: Center(
                                  child: Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.identity()
                                      ..scale(_mirrored != _previewArrivesMirrored ? -1.0 : 1.0, 1.0, 1.0),
                                    child: _kDemoImage
                                        ? AspectRatio(
                                            aspectRatio: 16 / 9,
                                            child: Image.asset(_kDemoAsset, fit: BoxFit.cover),
                                          )
                                        : _onMacOS
                                            ? AspectRatio(
                                                aspectRatio: 16 / 9,
                                                child: CameraMacOSView(
                                                  cameraMode: CameraMacOSMode.photo,
                                                  enableAudio: false,
                                                  fit: BoxFit.cover,
                                                  onCameraInizialized: (_) {},
                                                ),
                                              )
                                            : CameraPreview(_controller!),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      Positioned(
                        bottom: 24,
                        right: 24,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_isZoomed) ...[
                              FilledButton.tonalIcon(
                                onPressed: _resetZoom,
                                icon: const Icon(Icons.zoom_out_map),
                                label: const Text('Actual size'),
                              ),
                              const SizedBox(width: 12),
                            ],
                            FilledButton.icon(
                              onPressed: _toggleMirror,
                              icon: const Icon(Icons.flip),
                              label: Text(_mirrored ? 'Mirrored' : 'Not mirrored'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
