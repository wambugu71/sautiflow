import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The printed label spins under fixed reflections and an independent pickup.
class VinylArtwork extends StatefulWidget {
  const VinylArtwork({
    super.key,
    required this.playing,
    required this.primary,
    required this.secondary,
    required this.surface,
  });

  final bool playing;
  final Color primary;
  final Color secondary;
  final Color surface;

  @override
  State<VinylArtwork> createState() => _VinylArtworkState();
}

class _VinylArtworkState extends State<VinylArtwork>
    with SingleTickerProviderStateMixin {
  late final _turns = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800), // 33 1/3 rpm
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(VinylArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncPlayback();
  }

  void _syncPlayback() {
    if (widget.playing && !MediaQuery.disableAnimationsOf(context)) {
      if (!_turns.isAnimating) _turns.repeat();
    } else {
      _turns.stop();
    }
  }

  @override
  void dispose() {
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final accent = widget.primary;
    final tint = Color.lerp(accent, widget.secondary, .35)!;
    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _Platter(accent, tint, widget.surface),
                ),
              ),
              Align(
                alignment: const Alignment(-.112 / (1 - _labelFraction), 0),
                child: FractionallySizedBox(
                  widthFactor: _labelFraction,
                  heightFactor: _labelFraction,
                  child: RotationTransition(
                    turns: _turns,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _Label(accent, widget.secondary),
                      ),
                    ),
                  ),
                ),
              ),
              const Align(
                alignment: Alignment(-.112 / .975, 0),
                child: FractionallySizedBox(
                  widthFactor: .025,
                  heightFactor: .025,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: Alignment(-.38, -.5),
                        radius: .82,
                        colors: [Colors.white, _steel, _dark, _steel],
                        stops: [0, .25, .86, 1],
                      ),
                    ),
                  ),
                ),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: widget.playing ? 1 : 0),
                duration:
                    reduced ? Duration.zero : const Duration(milliseconds: 650),
                curve: Curves.easeInOutCubic,
                // Pivot at (365, 66) in the 400-unit drawing.
                builder: (_, value, child) => Transform.rotate(
                  angle: -.055 + .415 * value,
                  alignment: const Alignment(.825, -.67),
                  child: child,
                ),
                child: Align(
                  alignment: Alignment.topRight,
                  child: FractionallySizedBox(
                    widthFactor: .2,
                    heightFactor: .7,
                    child: RepaintBoundary(
                      child: CustomPaint(painter: _Pickup(accent)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Leave a small margin around the 148-unit label for antialiasing.
const _labelFraction = 152 / 400;
const _center = Offset(177.6, 200);
const _tau = 2 * math.pi;
const _dark = Color(0xff06080e);
const _steel = Color(0xffc9d4df);

Rect _circle(double radius) =>
    Rect.fromCircle(center: Offset.zero, radius: radius);
Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

Paint _glow(Color color, double sigma) => Paint()
  ..color = color
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

/// Fixed lighting: the two specular lobes stay under the same light as the arm.
class _Platter extends CustomPainter {
  const _Platter(this.primary, this.tint, this.surface);
  final Color primary;
  final Color tint;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 400);
    canvas.translate(_center.dx, _center.dy);
    final ink = _mix(_dark, surface, .12);
    final resin = _mix(ink, tint, .19);
    final highlight = _mix(primary, Colors.white, .5);
    final brush = Paint();
    canvas.drawCircle(const Offset(0, 9), 169, _glow(Colors.black87, 10));
    canvas.drawCircle(
        const Offset(-2, -3), 170, _glow(primary.withValues(alpha: .26), 12));
    canvas.drawCircle(const Offset(0, 3), 172, brush..color = _dark);
    brush.shader = SweepGradient(
      colors: [resin, highlight, resin, _dark, highlight, resin],
      stops: const [0, .14, .34, .52, .68, 1],
    ).createShader(_circle(172));
    canvas.drawCircle(Offset.zero, 172, brush);
    canvas.drawCircle(Offset.zero, 170, Paint()..color = ink);
    final peak = _mix(resin, highlight, .78);
    final mid = _mix(resin, primary, .24);
    brush.shader = SweepGradient(
      colors: [
        ink,
        resin,
        mid,
        peak,
        mid,
        resin,
        ink,
        resin,
        mid,
        _mix(peak, Colors.white, .14),
        mid,
        resin,
        ink
      ],
      stops: const [
        0,
        .064,
        .103,
        .149,
        .188,
        .244,
        .5,
        .55,
        .61,
        .67,
        .718,
        .817,
        1
      ],
    ).createShader(_circle(168));
    canvas.drawCircle(Offset.zero, 168, brush);
    // Different spacing and reflectance for each band of pressed grooves.
    final random = math.Random(17);
    brush
      ..shader = null
      ..style = PaintingStyle.stroke;
    for (double r = 74; r < 167; r += .43 + random.nextDouble() * .58) {
      brush
        ..strokeWidth = .2 + random.nextDouble() * .55
        ..color = random.nextBool()
            ? Colors.black.withValues(alpha: .12 + random.nextDouble() * .34)
            : highlight.withValues(alpha: .03 + random.nextDouble() * .13);
      canvas.drawCircle(Offset.zero, r, brush);
    }
    for (final r in [75.0, 94.0, 113.5, 138.0, 154.5, 167.0]) {
      canvas.drawCircle(
          Offset.zero,
          r,
          brush
            ..strokeWidth = 1.45
            ..color = Colors.black54);
      canvas.drawCircle(
          Offset.zero,
          r + 1,
          brush
            ..strokeWidth = .52
            ..color = highlight.withValues(alpha: .55));
    }
    brush
      ..style = PaintingStyle.fill
      ..shader = RadialGradient(
        colors: [
          ink,
          ink.withValues(alpha: .58),
          Colors.transparent,
          ink.withValues(alpha: .26)
        ],
        stops: const [0, .42, .83, 1],
      ).createShader(_circle(168));
    canvas.drawCircle(Offset.zero, 168, brush);
    // Keep groove reflections in the stationary layer.
    brush
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = .55;
    for (var i = 0; i < 86; i++) {
      brush.color =
          highlight.withValues(alpha: .04 + random.nextDouble() * .14);
      canvas.drawArc(
          _circle(77 + random.nextDouble() * 89),
          random.nextDouble() * _tau,
          .035 + random.nextDouble() * .42,
          false,
          brush);
    }
  }

  @override
  bool shouldRepaint(_Platter old) =>
      primary != old.primary || tint != old.tint || surface != old.surface;
}

/// The luminous printing rotates with the vinyl, behind the stationary spindle.
class _Label extends CustomPainter {
  const _Label(this.primary, this.secondary);
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 152);
    final light = _mix(primary, Colors.white, .38);
    final deep = _mix(_dark, primary, .14);
    final bright = _mix(light, secondary, .24);
    final brush = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [_mix(_dark, primary, .32), deep, _mix(_dark, secondary, .12)],
      ).createShader(_circle(74));
    canvas.drawCircle(Offset.zero, 74, brush);
    brush
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65
      ..color = light;
    canvas.drawCircle(Offset.zero, 70, brush);
    canvas.drawCircle(Offset.zero, 59, brush);
    canvas.drawCircle(
        Offset.zero,
        62,
        _glow(primary, 3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawCircle(Offset.zero, 62, brush..strokeWidth = 2.4);
    for (var i = 0; i < 120; i++) {
      final major = i % 10 == 0;
      final d = Offset.fromDirection(i * _tau / 120);
      brush
        ..color = major ? light : bright.withValues(alpha: .68)
        ..strokeWidth = major ? 1.45 : .6;
      canvas.drawLine(d * (major ? 51 : 54), d * 56, brush);
      if (i.isEven) {
        canvas.drawCircle(d * 66, major ? 1.1 : .28, brush);
      }
    }
    brush
      ..strokeCap = StrokeCap.round
      ..color = bright
      ..strokeWidth = 1;
    canvas.drawArc(_circle(47), -.65, 1.95, false, brush);
    canvas.drawArc(_circle(47), 1.64, 3.65, false, brush);
    // Rounded play emblem, with the metal spindle set into its centre.
    final mark = Path()
      ..moveTo(-20, -25)
      ..quadraticBezierTo(-20, -35, -11, -30)
      ..lineTo(32, -5)
      ..quadraticBezierTo(41, 0, 32, 5)
      ..lineTo(-11, 30)
      ..quadraticBezierTo(-20, 35, -20, 25)
      ..close();
    canvas.drawPath(
        mark,
        _glow(primary, 4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);
    brush
      ..strokeWidth = 2.4
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [light, primary, secondary],
      ).createShader(_circle(33));
    canvas.drawPath(mark, brush);
    canvas.save();
    canvas.scale(.66);
    canvas.drawPath(mark, brush..style = PaintingStyle.fill);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Label old) =>
      primary != old.primary || secondary != old.secondary;
}

class _Pickup extends CustomPainter {
  const _Pickup(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 80);
    final brush = Paint();
    final metal = _mix(_steel, accent, .12);
    final shadow = _mix(_dark, metal, .25);
    void bearing(Offset center, double radius) {
      canvas.drawCircle(center, radius + 1, Paint()..color = _dark);
      brush.shader = RadialGradient(
        center: const Alignment(-.38, -.5),
        radius: .82,
        colors: [Colors.white, metal, shadow, _dark, metal],
        stops: const [0, .26, .77, .89, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, brush);
    }

    void cylinder(Rect rect, double radius) {
      brush.shader = LinearGradient(
        colors: [shadow, metal, Colors.white, metal, shadow, _dark, metal],
        stops: const [0, .19, .32, .49, .73, .91, 1],
      ).createShader(rect);
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(radius)), brush);
    }

    canvas.translate(45, 66);
    canvas.drawCircle(const Offset(3, 6), 26, _glow(Colors.black87, 6));
    bearing(Offset.zero, 25);
    canvas.drawCircle(Offset.zero, 22, Paint()..color = _dark);
    // Counterweight, gimbal and cartridge all pivot around the same bearing.

    final silhouette = Path()
      ..addRect(const Rect.fromLTRB(-6, -42, 6, 163))
      ..addRect(const Rect.fromLTRB(-14, -48, 14, -23))
      ..moveTo(-6, 158)
      ..lineTo(6, 163)
      ..lineTo(-14, 204)
      ..lineTo(-31, 196)
      ..close();
    canvas.drawPath(
        silhouette.shift(const Offset(5, 7)), _glow(Colors.black87, 4));
    cylinder(const Rect.fromLTRB(-5, -37, 5, 163), 3);
    cylinder(const Rect.fromLTRB(-14, -49, 14, -23), 3);
    final edge = Paint()..color = Colors.black54;
    for (var i = 0; i < 9; i++) {
      final y = -46.0 + i * 2.4;
      canvas.drawLine(Offset(-14, y), Offset(14, y), edge);
    }
    bearing(Offset.zero, 17);
    canvas.drawCircle(Offset.zero, 13, edge);
    bearing(Offset.zero, 9);
    canvas.drawCircle(Offset.zero, 3, Paint()..color = _dark);
    cylinder(const Rect.fromLTRB(-7, 139, 7, 158), 2);
    canvas.translate(0, 157);
    canvas.rotate(.52);
    cylinder(const Rect.fromLTRB(-5, -3, 5, 26), 3);
    cylinder(const Rect.fromLTRB(-10, 14, 10, 48), 3);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTRB(-8, 15, 8, 50), const Radius.circular(2)),
        Paint()..color = const Color(0xff171b24));
    canvas.drawRect(
        const Rect.fromLTRB(-7, 39, 7, 49), Paint()..color = accent);
    for (final x in [-4.0, 4.0]) {
      bearing(Offset(x, 22), 1.6);
    }
    canvas.drawLine(
        const Offset(8, 30),
        const Offset(24, 34),
        Paint()
          ..color = metal
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_Pickup old) => accent != old.accent;
}
