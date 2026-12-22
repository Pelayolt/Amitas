import 'dart:math' as math;

import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/core/theme/theme_mode_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Iconic «A Mitas» ceramic plate logo matching the Espresso & Cream themed
/// icon: a warm cream plate framing one giant portion with a big fork and
/// three tiny portions with a miniature fork.
///
/// Drawn with `CustomPainter` (0 KB asset overhead, razor-sharp at any DPI,
/// mirrored identically as inline SVG on `/web_guest`).
class AmitasMark extends StatelessWidget {
  /// Creates an [AmitasMark].
  const AmitasMark({
    this.size = 32,
    this.plateColor,
    this.inkColor,
    super.key,
  });

  /// Square visual dimension in logical pixels.
  final double size;

  /// Background cream plate color (defaults to [AppTheme.logoCream]).
  final Color? plateColor;

  /// Foreground espresso color for slices, ring, and forks (defaults to
  /// [AppTheme.logoEspresso]).
  final Color? inkColor;

  @override
  Widget build(BuildContext context) {
    final resolvedPlate = plateColor ?? AppTheme.logoCream;
    final resolvedInk = inkColor ?? AppTheme.logoEspresso;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AmitasPlateLogoPainter(
          plateColor: resolvedPlate,
          inkColor: resolvedInk,
        ),
      ),
    );
  }
}

class _AmitasPlateLogoPainter extends CustomPainter {
  const _AmitasPlateLogoPainter({
    required this.plateColor,
    required this.inkColor,
  });

  final Color plateColor;
  final Color inkColor;

  // Built once lazily for 0 allocation overhead across repaints (Option 2
  // Swiss-minimalist geometry mapped from 108dp [18..90] -> [0..72]).
  static final Path _bigSlice = _roundedWedgePath(
    cx: 35.1,
    cy: 36,
    radius: 22.8,
    startDeg: 46,
    endDeg: 314,
    innerCorner: 2.6,
    outerCorner: 2.1,
  );
  static final Path _topSlice = _roundedWedgePath(
    cx: 38.4,
    cy: 36,
    radius: 20.8,
    startDeg: -43,
    endDeg: -18,
    innerCorner: 1.7,
    outerCorner: 1.5,
  );
  static final Path _midSlice = _roundedWedgePath(
    cx: 38.4,
    cy: 36,
    radius: 20.8,
    startDeg: -12.5,
    endDeg: 12.5,
    innerCorner: 1.7,
    outerCorner: 1.5,
  );
  static final Path _botSlice = _roundedWedgePath(
    cx: 38.4,
    cy: 36,
    radius: 20.8,
    startDeg: 18,
    endDeg: 43,
    innerCorner: 1.7,
    outerCorner: 1.5,
  );
  static final Path _forkPath = _buildMinimalForkPath();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 72.0;
    final topColor = Color.lerp(plateColor, inkColor, 0.72)!;
    final midColor = Color.lerp(plateColor, inkColor, 0.48)!;
    final botColor = Color.lerp(plateColor, inkColor, 0.85)!;

    canvas
      ..save()
      ..scale(scale, scale)
      // 1. Flat warm cream ceramic plate circle
      ..drawCircle(
        const Offset(36, 36),
        35.5,
        Paint()
          ..color = plateColor
          ..style = PaintingStyle.fill,
      )
      // 2. Crisp thin espresso plate ring
      ..drawCircle(
        const Offset(36, 36),
        27.4,
        Paint()
          ..color = inkColor.withAlpha(224)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      )
      // 3. Pure flat matte pie portions (1 giant + 3 tiny tonal steps)
      ..drawPath(_bigSlice, Paint()..color = inkColor)
      ..drawPath(_topSlice, Paint()..color = topColor)
      ..drawPath(_midSlice, Paint()..color = midColor)
      ..drawPath(_botSlice, Paint()..color = botColor);

    // 4. Big minimalist 3-tine fork carved cleanly in pure negative space
    _drawNegativeFork(
      canvas,
      dx: 24.5,
      dy: 41.8,
      angleDeg: 36,
      forkScale: 0.95,
    );

    // 5. Tiny minimalist 3-tine fork carved cleanly in pure negative space
    _drawNegativeFork(
      canvas,
      dx: 52.5,
      dy: 38.6,
      angleDeg: -42,
      forkScale: 0.46,
    );

    canvas.restore();
  }

  void _drawNegativeFork(
    Canvas canvas, {
    required double dx,
    required double dy,
    required double angleDeg,
    required double forkScale,
  }) {
    canvas
      ..save()
      ..translate(dx, dy)
      ..rotate(angleDeg * math.pi / 180)
      ..scale(forkScale, forkScale)
      ..drawPath(
        _forkPath,
        Paint()
          ..color = plateColor
          ..style = PaintingStyle.fill,
      )
      ..restore();
  }

  static Offset _polar(double cx, double cy, double r, double deg) {
    final rad = deg * math.pi / 180;
    return Offset(cx + r * math.cos(rad), cy + r * math.sin(rad));
  }

  static Path _roundedWedgePath({
    required double cx,
    required double cy,
    required double radius,
    required double startDeg,
    required double endDeg,
    required double innerCorner,
    required double outerCorner,
  }) {
    final sweep = ((endDeg - startDeg) % 360 + 360) % 360;
    final outerInsetDeg = (outerCorner / radius) * (180 / math.pi);
    final aStart = startDeg + outerInsetDeg;
    final arcSweepRad = (sweep - (2 * outerInsetDeg)) * math.pi / 180;

    final i1 = _polar(cx, cy, innerCorner, startDeg);
    final i2 = _polar(cx, cy, innerCorner, endDeg);
    final r1 = _polar(cx, cy, radius - outerCorner, startDeg);
    final r2 = _polar(cx, cy, radius - outerCorner, endDeg);
    final c1 = _polar(cx, cy, radius, aStart);
    final k1 = _polar(cx, cy, radius, startDeg);
    final k2 = _polar(cx, cy, radius, endDeg);

    return Path()
      ..moveTo(i1.dx, i1.dy)
      ..lineTo(r1.dx, r1.dy)
      ..quadraticBezierTo(k1.dx, k1.dy, c1.dx, c1.dy)
      ..arcTo(
        Rect.fromCircle(center: Offset(cx, cy), radius: radius),
        aStart * math.pi / 180,
        arcSweepRad,
        false,
      )
      ..quadraticBezierTo(k2.dx, k2.dy, r2.dx, r2.dy)
      ..lineTo(i2.dx, i2.dy)
      ..quadraticBezierTo(cx, cy, i1.dx, i1.dy)
      ..close();
  }

  static Path _buildMinimalForkPath() {
    return Path()
      ..moveTo(0, 14.8)
      ..cubicTo(-1.55, 14.8, -2, 13.7, -1.9, 12.1)
      ..lineTo(-1.25, 1.8)
      ..cubicTo(-1.2, 0.2, -3.6, -0.8, -3.75, -3.6)
      ..lineTo(-3.75, -12.6)
      ..cubicTo(-3.75, -13.95, -2.25, -13.95, -2.25, -12.6)
      ..lineTo(-2.25, -5.8)
      ..cubicTo(-2.25, -4.85, -0.85, -4.85, -0.85, -5.8)
      ..lineTo(-0.85, -13.1)
      ..cubicTo(-0.85, -14.45, 0.85, -14.45, 0.85, -13.1)
      ..lineTo(0.85, -5.8)
      ..cubicTo(0.85, -4.85, 2.25, -4.85, 2.25, -5.8)
      ..lineTo(2.25, -12.6)
      ..cubicTo(2.25, -13.95, 3.75, -13.95, 3.75, -12.6)
      ..lineTo(3.75, -3.6)
      ..cubicTo(3.6, -0.8, 1.2, 0.2, 1.25, 1.8)
      ..lineTo(1.9, 12.1)
      ..cubicTo(2, 13.7, 1.55, 14.8, 0, 14.8)
      ..close();
  }

  @override
  bool shouldRepaint(_AmitasPlateLogoPainter oldDelegate) =>
      oldDelegate.plateColor != plateColor || oldDelegate.inkColor != inkColor;
}

/// Option descriptor for [SlidingPillSwitcher].
@immutable
final class PillOption<T> {
  /// Creates a [PillOption].
  const PillOption({
    required this.value,
    required this.label,
    this.icon,
  });

  /// Domain/UI value represented by this segment.
  final T value;

  /// Human-readable label shown inside the pill.
  final String label;

  /// Optional compact leading icon.
  final IconData? icon;
}

/// Modern animated sliding capsule switcher (WhatsApp / iOS / Material 3
/// Expressive style) replacing rigid standard `SegmentedButton` borders.
class SlidingPillSwitcher<T> extends StatelessWidget {
  /// Creates a [SlidingPillSwitcher] for 2 options.
  const SlidingPillSwitcher({
    required this.options,
    required this.selected,
    required this.onChanged,
    this.height = 44,
    super.key,
  }) : assert(options.length == 2, 'SlidingPillSwitcher expects 2 options.');

  /// The two mutually exclusive options.
  final List<PillOption<T>> options;

  /// Currently selected value.
  final T selected;

  /// Callback triggered when tapping the alternate segment.
  final ValueChanged<T> onChanged;

  /// Total pill height.
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final isFirst = options[0].value == selected;

    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.inset,
        borderRadius: BorderRadius.circular(999),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final thumbWidth = constraints.maxWidth / 2;
          return Stack(
            children: [
              AnimatedAlign(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment:
                    isFirst ? Alignment.centerLeft : Alignment.centerRight,
                child: Container(
                  width: thumbWidth,
                  height: double.infinity,
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(18),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final option in options)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (option.value != selected) {
                            HapticFeedback.selectionClick();
                            onChanged(option.value);
                          }
                        },
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (option.icon != null) ...[
                                Icon(
                                  option.icon,
                                  size: 16,
                                  color: option.value == selected
                                      ? colors.ink
                                      : colors.inkMuted,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: Text(
                                  option.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: option.value == selected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: option.value == selected
                                        ? colors.ink
                                        : colors.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Circular dashed-outline action button (`+` diner in Stories strip).
class DashedCircleButton extends StatelessWidget {
  /// Creates a [DashedCircleButton].
  const DashedCircleButton({
    required this.onTap,
    required this.icon,
    this.size = 54,
    super.key,
  });

  /// Tap callback.
  final VoidCallback onTap;

  /// Center icon.
  final IconData icon;

  /// Diameter of the circular button.
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _DashedCirclePainter(
              color: colors.vermut.withAlpha(170),
              fillColor: colors.vermutSoft.withAlpha(140),
            ),
            child: Center(
              child: Icon(icon, color: colors.vermut, size: 24),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({
    required this.color,
    required this.fillColor,
  });

  final Color color;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide / 2) - 1.5;

    canvas.drawCircle(
      center,
      radius - 1,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    final stroke = Paint()
      ..color = color
      ..strokeWidth = 1.7
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const dashCount = 14;
    const step = (2 * math.pi) / dashCount;
    const dashSweep = step * 0.52;
    final rect = Rect.fromCircle(center: center, radius: radius);

    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * step, dashSweep, false, stroke);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.fillColor != fillColor;
}

/// Subtle rounded camera viewfinder corner brackets for the Hero capture card.
class ViewfinderCornerPainter extends CustomPainter {
  /// Creates a [ViewfinderCornerPainter].
  const ViewfinderCornerPainter({required this.color});

  /// Stroke color of the corner brackets.
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const pad = 14.0;
    const len = 18.0;
    const r = 8.0;

    // Top-left
    canvas
      ..drawPath(
        Path()
          ..moveTo(pad, pad + len)
          ..lineTo(pad, pad + r)
          ..quadraticBezierTo(pad, pad, pad + r, pad)
          ..lineTo(pad + len, pad),
        paint,
      )
      // Top-right
      ..drawPath(
        Path()
          ..moveTo(size.width - pad - len, pad)
          ..lineTo(size.width - pad - r, pad)
          ..quadraticBezierTo(size.width - pad, pad, size.width - pad, pad + r)
          ..lineTo(size.width - pad, pad + len),
        paint,
      )
      // Bottom-left
      ..drawPath(
        Path()
          ..moveTo(pad, size.height - pad - len)
          ..lineTo(pad, size.height - pad - r)
          ..quadraticBezierTo(
            pad,
            size.height - pad,
            pad + r,
            size.height - pad,
          )
          ..lineTo(pad + len, size.height - pad),
        paint,
      )
      // Bottom-right
      ..drawPath(
        Path()
          ..moveTo(size.width - pad - len, size.height - pad)
          ..lineTo(size.width - pad - r, size.height - pad)
          ..quadraticBezierTo(
            size.width - pad,
            size.height - pad,
            size.width - pad,
            size.height - pad - r,
          )
          ..lineTo(size.width - pad, size.height - pad - len),
        paint,
      );
  }

  @override
  bool shouldRepaint(ViewfinderCornerPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Crisp micro-serrated ticket bottom edge for the boutique PNG summary card.
class TicketSerratedEdge extends StatelessWidget {
  /// Creates a [TicketSerratedEdge].
  const TicketSerratedEdge({
    required this.paperColor,
    required this.backdropColor,
    this.height = 10,
    super.key,
  });

  /// Color of the receipt paper teeth.
  final Color paperColor;

  /// Background color visible in the notches.
  final Color backdropColor;

  /// Height of the serrated tooth band.
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _TicketSerratedPainter(
          paperColor: paperColor,
          backdropColor: backdropColor,
        ),
      ),
    );
  }
}

class _TicketSerratedPainter extends CustomPainter {
  const _TicketSerratedPainter({
    required this.paperColor,
    required this.backdropColor,
  });

  final Color paperColor;
  final Color backdropColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = backdropColor,
    );

    const toothWidth = 14.0;
    final count = (size.width / toothWidth).ceil();
    final step = size.width / math.max(1, count);

    final path = Path()..moveTo(0, 0);
    for (var i = 0; i < count; i++) {
      final startX = i * step;
      path
        ..lineTo(startX + (step / 2), size.height)
        ..lineTo(startX + step, 0);
    }
    path.close();

    canvas.drawPath(path, Paint()..color = paperColor);
  }

  @override
  bool shouldRepaint(_TicketSerratedPainter oldDelegate) =>
      oldDelegate.paperColor != paperColor ||
      oldDelegate.backdropColor != backdropColor;
}

/// Compact 1-tap Sun/Moon pill toggling between Light («Crema de Mesa») and
/// Dark («Espresso Nocturno») themes.
class ThemeToggleButton extends StatelessWidget {
  /// Creates a [ThemeToggleButton].
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ThemeModeCubit?>();
    if (cubit == null) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.amitasColors;

    return IconButton(
      tooltip: isDark ? 'Modo día (Crema de Mesa)' : 'Modo noche (Espresso)',
      onPressed: () {
        HapticFeedback.lightImpact();
        cubit.toggle(Theme.of(context).brightness);
      },
      style: IconButton.styleFrom(
        backgroundColor: colors.inset,
        foregroundColor: colors.ink,
        minimumSize: const Size(38, 38),
        padding: EdgeInsets.zero,
      ),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: Icon(
          isDark ? Icons.wb_sunny_rounded : Icons.nightlight_round,
          key: ValueKey(isDark),
          size: 19,
        ),
      ),
    );
  }
}
