library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:yandex_maps_mapkit_lite/image.dart' as ymk_img;

import '../app_theme.dart';

bool isMapkitReady = false;

Widget buildMapkitPlaceholder(PolotnoColors colors) {
  return ColoredBox(
    color: colors.voidBg,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(
          'Карта Яндекс не инициализирована.\nПередайте --dart-define=MAPKIT_API_KEY=<ключ>.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTheme.fontUi,
            fontSize: 13,
            color: colors.ink2,
            height: 1.4,
          ),
        ),
      ),
    ),
  );
}

class MapIcons {
  static Future<ui.Image> _render(
    double logicalSize,
    double dpr,
    void Function(Canvas canvas, Size size) draw,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr);
    draw(canvas, Size(logicalSize, logicalSize));
    final picture = recorder.endRecording();
    final px = (logicalSize * dpr).round().clamp(1, 512);
    return picture.toImage(px, px);
  }

  static ymk_img.ImageProvider cluster({
    required int count,
    required Color fill,
    required Color stroke,
    required Color textColor,
    required double size,
    required double dpr,
  }) {
    final id = 'cluster_${count}_${fill.toARGB32()}_${stroke.toARGB32()}_${size.round()}_${(dpr * 10).round()}';
    return ymk_img.ImageProvider(
      () => _render(size, dpr, (canvas, s) {
        final center = Offset(s.width / 2, s.height / 2);
        final r = s.width / 2 - 1.5;
        canvas.drawCircle(center, r, Paint()..color = fill);
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..color = stroke
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
        if (count > 1) {
          final painter = TextPainter(
            text: TextSpan(
              text: '$count',
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          painter.paint(
            canvas,
            Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
          );
        }
      }),
      id: id,
    );
  }

  static ymk_img.ImageProvider hollowDot({
    required Color stroke,
    required double dpr,
    double size = 22.0,
  }) {
    final id = 'hollow_${stroke.toARGB32()}_${(dpr * 10).round()}';
    return ymk_img.ImageProvider(
      () => _render(size, dpr, (canvas, s) {
        final center = Offset(s.width / 2, s.height / 2);
        canvas.drawCircle(
          center,
          s.width / 2 - 2.0,
          Paint()
            ..color = stroke
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      }),
      id: id,
    );
  }

  static ymk_img.ImageProvider userDot({
    required Color fill,
    required Color outline,
    required double dpr,
    double size = 56.0,
  }) {
    final id = 'user_dot_${fill.toARGB32()}_${outline.toARGB32()}_${(dpr * 10).round()}';
    return ymk_img.ImageProvider(
      () => _render(size, dpr, (canvas, s) {
        final center = Offset(s.width / 2, s.height / 2);
        canvas.drawCircle(
          center,
          s.width / 2,
          Paint()..color = fill.withValues(alpha: 0.16),
        );
        canvas.drawCircle(center, 9, Paint()..color = fill);
        canvas.drawCircle(
          center,
          9,
          Paint()
            ..color = outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.0,
        );
      }),
      id: id,
    );
  }

  static ymk_img.ImageProvider userArrow({
    required Color fill,
    required Color outline,
    required double dpr,
    double size = 56.0,
  }) {
    final id = 'user_arrow_${fill.toARGB32()}_${outline.toARGB32()}_${(dpr * 10).round()}';
    return ymk_img.ImageProvider(
      () => _render(size, dpr, (canvas, s) {
        final center = Offset(s.width / 2, s.height / 2);
        canvas.drawCircle(
          center,
          s.width / 2,
          Paint()..color = fill.withValues(alpha: 0.16),
        );
        const w = 28.0;
        const h = 34.0;
        final ox = (s.width - w) / 2;
        final oy = (s.height - h) / 2;
        final tip = Offset(ox + w / 2, oy);
        final right = Offset(ox + w, oy + h);
        final notch = Offset(ox + w / 2, oy + h * 0.72);
        final left = Offset(ox, oy + h);

        final body = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(right.dx, right.dy)
          ..lineTo(notch.dx, notch.dy)
          ..lineTo(left.dx, left.dy)
          ..close();

        final shade = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(right.dx, right.dy)
          ..lineTo(notch.dx, notch.dy)
          ..close();

        canvas.drawShadow(body, Colors.black, 4, false);
        canvas.drawPath(
          body,
          Paint()
            ..color = outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(body, Paint()..color = fill);
        canvas.drawPath(
          shade,
          Paint()..color = Colors.black.withValues(alpha: 0.16),
        );
      }),
      id: id,
    );
  }
}
