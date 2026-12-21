import 'dart:math' as math;

import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/core/theme/theme_mode_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Iconic geometric «A Mitas» monogram: two shifted semicircles split cleanly
/// down the middle (*literally «a mitas»*) with a warm olive/mint spark dot.
///
/// Drawn with `CustomPainter` (0 KB asset overhead, 100 % offline crisp at any
/// DPI, mirrored as inline SVG on `/web_guest`).
class AmitasMark extends StatelessWidget {
  /// Creates an [AmitasMark].
  const AmitasMark({
    this.size = 30,
    this.primaryColor,
    this.secondaryColor,
    this.sparkColor,
    super.key,
  });

  /// Square visual dimension in logical pixels.
  final double size;

  /// Upper-left half color (defaults to brand Vermut).
  final Color? primaryColor;

  /// Lower-right half color (defaults to active ink).
  final Color? secondaryColor;

  /// Accent dot color (defaults to active success green).
  final Color? sparkColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AmitasMarkPainter(
          primary: primaryColor ?? colors.vermut,
          secondary: secondaryColor ?? colors.ink,
          spark: sparkColor ?? colors.success,
        ),
      ),
    );
  }
}

class _AmitasMarkPainter extends CustomPainter {
  const _AmitasMarkPainter({
    required this.primary,
    required this.secondary,
    required this.spark,
  });

  final Color primary;
  final Color secondary;
  final Color spark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * 0.40;
    final center = Offset(size.width / 2, size.height / 2);
    final shift = size.shortestSide * 0.085;

    final leftCenter = Offset(center.dx - shift, center.dy - shift * 0.55);
    final rightCenter = Offset(center.dx + shift, center.dy + shift * 0.55);

    final primaryPaint = Paint()
      ..color = primary
      ..style = PaintingStyle.fill;
    final secondaryPaint = Paint()
      ..color = secondary
      ..style = PaintingStyle.fill;
    final sparkPaint = Paint()
      ..color = spark
      ..style = PaintingStyle.fill;

    // Upper-left semicircle (cut at -45 deg / 135 deg)
    canvas
      ..drawArc(
        Rect.fromCircle(center: leftCenter, radius: r),
        3 * math.pi / 4,
        math.pi,
        true,
        primaryPaint,
      )
      // Lower-right semicircle shifted symmetrically
      ..drawArc(
        Rect.fromCircle(center: rightCenter, radius: r),
        -math.pi / 4,
        math.pi,
        true,
        secondaryPaint,
      )
      // Subtle spark dot at the upper-right split vertex
      ..drawCircle(
        Offset(center.dx + r * 0.82, center.dy - r * 0.72),
        size.shortestSide * 0.095,
        sparkPaint,
      );
  }

  @override
  bool shouldRepaint(_AmitasMarkPainter oldDelegate) =>
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary ||
      oldDelegate.spark != spark;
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
              fillColor: colors.vermutSoft.withAlpha(110),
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

/// Compact 1-tap Sun/Moon pill toggling between Light («Papel de Mesa») and
/// Dark («Bistró Nocturno») themes.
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
      tooltip: isDark ? 'Modo día (Papel de Mesa)' : 'Modo noche (Bistró)',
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
