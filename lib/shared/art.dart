import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'palette.dart';

const accent = LunaPalette.lavender,
    mint = LunaPalette.mint,
    muted = LunaPalette.muted,
    panel = LunaPalette.panel,
    ink = LunaPalette.ink;

class Dusk extends CustomPainter {
  final int variant;
  Dusk(this.variant);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, r = Random(11), p = Paint();
    final color = [LunaPalette.sunsetCoral, mint, accent][variant % 3];
    canvas.drawRect(
      Offset.zero & size,
      p
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            LunaPalette.twilight,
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
        p..color = LunaPalette.whiteMuted,
      );
    }
    canvas.drawCircle(
      Offset(w * (w < 100 ? 0.63 : .78), h * .4),
      h * .181,
      p..color = LunaPalette.moonlight,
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
        p..color = Color.lerp(LunaPalette.ridge, ink, j / 3)!,
      );
    }
    if (w > 100)
      canvas.drawRect(
        Offset.zero & size,
        p
          ..shader = const LinearGradient(
            colors: [Color(0xff211d34), LunaPalette.artOverlayMid, LunaPalette.artOverlaySoft],
            stops: [0, .47, 1],
          ).createShader(Offset.zero & size),
      );
  }

  @override
  bool shouldRepaint(Dusk old) => old.variant != variant;
}

class OrbitMark extends StatelessWidget {
  final double size;
  const OrbitMark({super.key, this.size = 38});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _OrbitPainter());
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter();
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 512, size.height / 512);
    const square = Rect.fromLTWH(0, 0, 512, 512);
    c.drawRRect(
      RRect.fromRectAndRadius(square, const Radius.circular(120)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff302347), Color(0xff130f22)],
        ).createShader(square),
    );
    void ring(bool front) {
      c.save();
      c.translate(256, 256);
      c.rotate(-26 * pi / 180);
      c.drawArc(
        Rect.fromCenter(center: const Offset(0, 11), width: 404, height: 114),
        0,
        front ? pi : 2 * pi,
        false,
        Paint()
          ..color = front ? mint : LunaPalette.orbitViolet
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round,
      );
      c.restore();
    }

    ring(false);
    c.drawPath(
      Path()
        ..moveTo(242, 97)
        ..cubicTo(120, 109, 69, 257, 148, 351)
        ..cubicTo(226, 444, 377, 407, 406, 287)
        ..cubicTo(334, 364, 192, 317, 192, 208)
        ..cubicTo(192, 161, 211, 125, 242, 97)
        ..close(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xfffff3f1), accent, LunaPalette.orbitGlow],
        ).createShader(square),
    );
    ring(true);
    c.drawPath(
      Path()
        ..moveTo(316, 104)
        ..quadraticBezierTo(325, 168, 381, 178)
        ..quadraticBezierTo(325, 187, 316, 250)
        ..quadraticBezierTo(305, 186, 252, 178)
        ..quadraticBezierTo(306, 167, 316, 104),
      Paint()..color = LunaPalette.orbitSpark,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) => false;
}

class LunaDialog extends StatelessWidget {
  final Widget title, content;
  final List<Widget> actions;
  const LunaDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 420;
            return SingleChildScrollView(
              padding: EdgeInsets.all(narrow ? 18 : 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const OrbitMark(size: 34),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DefaultTextStyle(
                          style:
                              theme.dialogTheme.titleTextStyle ??
                              theme.textTheme.titleLarge!,
                          child: title,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  DefaultTextStyle(
                    style:
                        theme.dialogTheme.contentTextStyle ??
                        theme.textTheme.bodyMedium!,
                    child: content,
                  ),
                  const SizedBox(height: 20),
                  if (narrow)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: actions,
                    )
                  else
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 10,
                      runSpacing: 8,
                      children: actions,
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
