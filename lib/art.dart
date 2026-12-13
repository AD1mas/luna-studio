import 'dart:math';
import 'package:flutter/material.dart';

const accent = Color(0xffcfb2ff),
    mint = Color(0xff92e1ce),
    muted = Color(0xffb1acbf),
    panel = Color(0xff201e2b),
    ink = Color(0xff121119);

class Dusk extends CustomPainter {
  final int variant;
  Dusk(this.variant);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, r = Random(11), p = Paint();
    final color = [const Color(0xffffab99), mint, accent][variant % 3];
    canvas.drawRect(
      Offset.zero & size,
      p
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xff302452),
            Color.lerp(accent, color, .35)!,
            color,
          ],
        ).createShader(Offset.zero & size),
    );
    p.shader = null;
    for (int i = 0; i < w * .29; i++) {
      canvas.drawCircle(
        Offset(w * r.nextDouble(), h * r.nextDouble() * .58),
        r.nextDouble() * 1.1,
        p..color = Colors.white70,
      );
    }
    canvas.drawCircle(
      Offset(w * (w < 100 ? 0.63 : .78), h * .4),
      h * .181,
      p..color = const Color(0xffffefd8),
    );
    for (int j = 0; j < 4; j++) {
      final path = Path()..moveTo(0, h);
      for (double x = 0; x <= w + 4; x += 3) {
        path.lineTo(
          x,
          h *
              (.5 +
                  .119 * j +
                  .08 * sin(x / h * 3 + j * 6.9) +
                  .035 * sin(x / h * 9 + j) +
                  .022 * r.nextDouble()),
        );
      }
      path.lineTo(w, h);
      canvas.drawPath(
        path,
        p..color = Color.lerp(const Color(0xff895e97), ink, j / 3)!,
      );
    }
    if (w > 100)
      canvas.drawRect(
        Offset.zero & size,
        p
          ..shader = const LinearGradient(
            colors: [Color(0xff211d34), Color(0xe626213b), Colors.transparent],
            stops: [0, .3, .85],
          ).createShader(Offset.zero & size),
      );
  }

  @override
  bool shouldRepaint(Dusk old) => old.variant != variant;
}
