import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../data/models/prayer_time.dart';

class PrayerTimeCard extends StatelessWidget {
  const PrayerTimeCard({
    super.key,
    required this.prayerTime,
    required this.isNextPrayer,
    required this.notificationsEnabled,
    required this.notificationsAllowed,
    required this.onTap,
    this.unavailable = false,
  });

  final PrayerTime prayerTime;
  final bool isNextPrayer;
  final bool notificationsEnabled;
  final bool? notificationsAllowed;
  final VoidCallback? onTap;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = isNextPrayer ? colors.onPrimaryContainer : colors.primary;
    final border = isNextPrayer ? colors.primary : colors.outlineVariant;

    final time = unavailable ? '--:--' : prayerTime.formattedTime;
    final active = notificationsEnabled && notificationsAllowed == true;
    final status = notificationsAllowed == false
        ? 'sistem bildirim izni kapalı'
        : !notificationsEnabled
        ? 'bildirim kapalı'
        : active
        ? 'bildirim açık'
        : 'bildirim izni durumu bilinmiyor';
    return Semantics(
      container: true,
      button: onTap != null,
      onTap: onTap,
      selected: isNextPrayer,
      label: '${prayerTime.name}, $time, $status',
      excludeSemantics: true,
      child: Card(
        color: isNextPrayer ? colors.primaryContainer : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 76),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      PrayerTimeIcon(name: prayerTime.name, color: accent),
                      Positioned(
                        right: -18,
                        top: 0,
                        child: Icon(
                          active
                              ? Icons.notifications_none
                              : Icons.notifications_off_outlined,
                          size: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    prayerTime.name,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    time,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PrayerTimeIcon extends StatelessWidget {
  const PrayerTimeIcon({super.key, required this.name, required this.color});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(24),
    painter: _PrayerTimePainter(name, color),
  );
}

class _PrayerTimePainter extends CustomPainter {
  const _PrayerTimePainter(this.name, this.color);

  final String name;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    void line(double x, double y, double endX, double endY) =>
        canvas.drawLine(Offset(x, y), Offset(endX, endY), ink);

    void ray(Offset center, double angle, double start, double end) {
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        center + direction * start,
        center + direction * end,
        ink,
      );
    }

    void fullSun(Offset center, {double radius = 4}) {
      canvas.drawCircle(center, radius, ink);
      for (var index = 0; index < 8; index++) {
        ray(center, index * math.pi / 4, radius + 2.25, radius + 4);
      }
    }

    void horizonSun(double horizon) {
      final center = Offset(12, horizon);
      final circle = Rect.fromCircle(center: center, radius: 4);
      canvas.drawArc(circle, math.pi, math.pi, false, ink);
      for (final angle in [-math.pi * .8, -math.pi / 2, -math.pi * .2]) {
        ray(center, angle, 6.25, 8);
      }
      line(3, horizon, 21, horizon);
    }

    switch (name) {
      case 'İmsak':
        line(3, 17, 21, 17);
        line(8, 20, 16, 20);
        line(12, 7, 12, 12);
        line(6, 10, 8, 12);
        line(18, 10, 16, 12);
      case 'Güneş':
        horizonSun(17);
        line(9, 20, 15, 20);
      case 'Öğle':
        fullSun(const Offset(12, 12));
      case 'İkindi':
        fullSun(const Offset(10, 9), radius: 3.5);
        line(13, 19, 16, 21);
        line(16, 21, 21, 21);
      case 'Akşam':
        horizonSun(13);
        line(8, 17, 16, 17);
        line(10, 20, 14, 20);
      case 'Yatsı':
        canvas.drawPath(
          Path()
            ..moveTo(13, 4)
            ..cubicTo(4, 3, 2, 14, 8, 18)
            ..cubicTo(11, 20, 15, 19, 17, 15)
            ..cubicTo(10, 17, 7, 9, 13, 4)
            ..close(),
          ink,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PrayerTimePainter oldDelegate) =>
      name != oldDelegate.name || color != oldDelegate.color;
}
