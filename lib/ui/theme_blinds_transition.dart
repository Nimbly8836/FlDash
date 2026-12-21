import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

const double _cos30 = 0.8660254037844387; // cos(pi / 6)
const double _sin30 = 0.5;
const double _bandTargetWidth = 110.0;
const Duration themeBlindsDuration = Duration(milliseconds: 820);

/// Pure geometry model for the 30-degree diagonal Venetian-blinds reveal.
@immutable
class BlindsGeometry {
  const BlindsGeometry({
    required this.size,
    required this.acrossSpan,
    required this.alongStart,
    required this.alongEnd,
    required this.bands,
    required this.pitch,
    required this.originBand,
    required this.stagger,
  });

  factory BlindsGeometry.compute(Size size, {Offset? origin}) {
    final w = size.width;
    final h = size.height;
    final acrossSpan = w * _sin30 + h * _cos30;
    final alongStart = -h * _sin30 - 2.0;
    final alongEnd = w * _cos30 + 2.0;
    final bands = math.max(6, (acrossSpan / _bandTargetWidth).round());
    final pitch = acrossSpan / bands;
    final ox = origin?.dx ?? w;
    final oy = origin?.dy ?? 0.0;
    final rawBand = ((ox * _sin30 + oy * _cos30) / pitch).floor();
    final originBand = rawBand.clamp(0, bands - 1);
    final maxDistance = math.max(originBand, bands - 1 - originBand);
    final stagger = 0.5 / math.max(maxDistance, 1);
    return BlindsGeometry(
      size: size,
      acrossSpan: acrossSpan,
      alongStart: alongStart,
      alongEnd: alongEnd,
      bands: bands,
      pitch: pitch,
      originBand: originBand,
      stagger: stagger,
    );
  }

  final Size size;
  final double acrossSpan;
  final double alongStart;
  final double alongEnd;
  final int bands;
  final double pitch;
  final int originBand;
  final double stagger;

  static Offset toScreen(double across, double along) => Offset(
    across * _sin30 + along * _cos30,
    across * _cos30 - along * _sin30,
  );

  static double easeOutCubic(double u) {
    final inv = 1.0 - u;
    return 1.0 - inv * inv * inv;
  }

  double localProgress(int band, double t) =>
      ((t - (band - originBand).abs() * stagger) * 2.0).clamp(0.0, 1.0);

  /// Returns the 4 screen-space corners for each active band at linear progress [t].
  List<List<Offset>> polygonsAt(double t) {
    final polygons = <List<Offset>>[];
    for (var b = 0; b < bands; b++) {
      final local = localProgress(b, t);
      if (local <= 0) continue;
      final eased = easeOutCubic(local);
      final centre = (b + 0.5) * pitch;
      final half = (pitch / 2.0 + 1.0) * eased;
      polygons.add([
        toScreen(centre - half, alongStart),
        toScreen(centre - half, alongEnd),
        toScreen(centre + half, alongEnd),
        toScreen(centre + half, alongStart),
      ]);
    }
    return polygons;
  }

  Path buildPath(double t) {
    final path = Path();
    if (t >= 1.0) {
      path.addRect(Offset.zero & size);
      return path;
    }
    for (final quad in polygonsAt(t)) {
      path.addPolygon(quad, true);
    }
    return path;
  }
}

/// Resolves the center of a widget's bounding box in global coordinates,
/// prioritizing layout geometry over pointer coordinates so keyboard activation
/// originates from the exact trigger control.
Offset? originCenterOf(BuildContext? context) {
  if (context == null) return null;
  final render = context.findRenderObject();
  if (render is! RenderBox || !render.hasSize || !render.attached) return null;
  final topLeft = render.localToGlobal(Offset.zero);
  return topLeft + render.size.center(Offset.zero);
}

/// Reusable root wrapper that captures a snapshot of the previous theme,
/// switches immediately to the new theme, and reveals it over 820ms (linear)
/// using staggered 30-degree parallel bands originating from the trigger button.
class ThemeBlindsTransition extends StatefulWidget {
  const ThemeBlindsTransition({
    super.key,
    required this.child,
    this.prefersReducedMotion,
  });

  final Widget child;
  final bool Function()? prefersReducedMotion;

  static ThemeBlindsTransitionState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<ThemeBlindsTransitionState>();

  @override
  State<ThemeBlindsTransition> createState() => ThemeBlindsTransitionState();
}

class ThemeBlindsTransitionState extends State<ThemeBlindsTransition>
    with SingleTickerProviderStateMixin {
  final _boundaryKey = GlobalKey();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: themeBlindsDuration,
  )..addStatusListener(_handleStatus);

  ui.Image? _snapshot;
  Offset? _origin;
  bool _capturing = false;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _disposeSnapshot();
    }
  }

  void _disposeSnapshot() {
    final old = _snapshot;
    if (old == null) return;
    _snapshot = null;
    if (mounted) setState(() {});
    old.dispose();
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  /// Triggers a theme change with the 30-degree blinds transition.
  /// Pass [originRect] or [originContext] to originate from the trigger button's
  /// bounding box center; falls back to top-right `(W, 0)` when unavailable.
  Future<void> toggleTheme({
    required VoidCallback onApply,
    Rect? originRect,
    BuildContext? originContext,
    bool animate = true,
  }) async {
    final reduced =
        !animate ||
        MediaQuery.disableAnimationsOf(context) ||
        (widget.prefersReducedMotion?.call() ?? false);
    if (reduced || _capturing) {
      _controller.stop();
      _disposeSnapshot();
      onApply();
      return;
    }

    final origin = originRect?.center ?? originCenterOf(originContext);
    final boundary =
        _boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize) {
      onApply();
      return;
    }

    _capturing = true;
    ui.Image? captured;
    try {
      final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
      captured = await boundary.toImage(pixelRatio: dpr);
    } catch (_) {
      captured = null;
    } finally {
      _capturing = false;
    }

    if (!mounted) {
      captured?.dispose();
      return;
    }
    if (captured == null) {
      onApply();
      return;
    }

    _controller.reset();
    final previous = _snapshot;
    _snapshot = captured;
    _origin = origin;
    previous?.dispose();
    onApply();
    setState(() {});
    unawaited(_controller.forward(from: 0.0));
  }

  @override
  Widget build(BuildContext context) {
    final live = RepaintBoundary(key: _boundaryKey, child: widget.child);
    final snapshot = _snapshot;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (snapshot != null)
          Positioned.fill(
            child: IgnorePointer(
              child: RawImage(image: snapshot, fit: BoxFit.fill),
            ),
          ),
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) => ClipPath(
            clipBehavior: _snapshot == null ? Clip.none : Clip.antiAlias,
            clipper: _snapshot == null
                ? null
                : _BlindsClipper(progress: _controller.value, origin: _origin),
            child: child,
          ),
          child: live,
        ),
      ],
    );
  }
}

class _BlindsClipper extends CustomClipper<Path> {
  const _BlindsClipper({required this.progress, required this.origin});

  final double progress;
  final Offset? origin;

  @override
  Path getClip(Size size) {
    if (size.isEmpty) return Path();
    return BlindsGeometry.compute(size, origin: origin).buildPath(progress);
  }

  @override
  bool shouldReclip(_BlindsClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.origin != origin;
}
