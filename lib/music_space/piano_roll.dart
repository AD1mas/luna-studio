import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'arrangement.dart';

/// A compact, horizontally scrollable piano-roll view for the generated
/// melody. Notes are real ArrangementNote events and open the existing editor.
class MelodyPianoRoll extends StatelessWidget {
  const MelodyPianoRoll({
    super.key,
    required this.arrangement,
    required this.onEdit,
  });

  final MusicArrangement? arrangement;
  final ValueChanged<ArrangementNote> onEdit;

  static const _pitchNames = [
    'C',
    'C♯',
    'D',
    'D♯',
    'E',
    'F',
    'F♯',
    'G',
    'G♯',
    'A',
    'A♯',
    'B',
  ];

  static String _noteName(int midi) =>
      '${_pitchNames[midi % 12]}${midi ~/ 12 - 1}';

  @override
  Widget build(BuildContext context) {
    final current = arrangement;
    final notes =
        current?.notes
            .where((note) => note.trackId == 'melody')
            .toList(growable: false) ??
        const <ArrangementNote>[];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.piano),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'MELODY · PIANO ROLL',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: .7,
                    ),
                  ),
                ),
                Text(
                  '${notes.length} нот',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              'Висота ноти показана вертикально, час і тривалість — горизонтально. Торкнися ноти, щоб змінити її.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (current == null || notes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Text('Мелодію ще не згенеровано.'),
              )
            else
              _roll(context, current, notes),
          ],
        ),
      ),
    );
  }

  Widget _roll(
    BuildContext context,
    MusicArrangement arrangement,
    List<ArrangementNote> notes,
  ) {
    final lowest = notes
        .map((note) => note.midi)
        .reduce((a, b) => a < b ? a : b);
    final highest = notes
        .map((note) => note.midi)
        .reduce((a, b) => a > b ? a : b);
    var minPitch = (lowest - 2).clamp(48, 95).toInt();
    var maxPitch = (highest + 2).clamp(60, 96).toInt();
    if (maxPitch - minPitch < 12) {
      final center = (maxPitch + minPitch) ~/ 2;
      minPitch = (center - 6).clamp(48, 84).toInt();
      maxPitch = (minPitch + 12).clamp(60, 96).toInt();
    }
    final pitchRows = maxPitch - minPitch + 1;
    const rowHeight = 14.0;
    const labelWidth = 34.0;
    final height = (pitchRows * rowHeight).toDouble();
    final bars =
        ((arrangement.loopEndTick - arrangement.loopStartTick) /
                arrangement.ticksPerBar)
            .ceil();
    final width = (bars * 96.0).toDouble();
    final totalTicks = arrangement.loopEndTick - arrangement.loopStartTick;
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: labelWidth,
          height: height,
          child: Column(
            children: [
              for (var pitch = maxPitch; pitch >= minPitch; pitch--)
                SizedBox(
                  height: rowHeight,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: pitch % 12 == 0
                        ? Text(
                            _noteName(pitch),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  fontSize: 9,
                                  color: colors.onSurfaceVariant,
                                ),
                          )
                        : null,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _PianoRollGridPainter(
                        minPitch: minPitch,
                        maxPitch: maxPitch,
                        ticksPerBar: arrangement.ticksPerBar,
                        color: colors.outlineVariant,
                        darkRowColor: colors.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  for (final note in notes)
                    if (note.midi >= minPitch && note.midi <= maxPitch)
                      Positioned(
                        left:
                            ((note.startTick - arrangement.loopStartTick) /
                                    totalTicks *
                                    width)
                                .clamp(0.0, width)
                                .toDouble(),
                        top: ((maxPitch - note.midi) * rowHeight + 1)
                            .toDouble(),
                        width: math
                            .max(
                              8.0,
                              (note.durationTicks / totalTicks * width)
                                  .clamp(8.0, width)
                                  .toDouble(),
                            )
                            .toDouble(),
                        height: rowHeight - 2,
                        child: Tooltip(
                          message: 'Редагувати ${_noteName(note.midi)}',
                          child: Material(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(3),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(3),
                              onTap: () => onEdit(note),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _noteName(note.midi),
                                    maxLines: 1,
                                    overflow: TextOverflow.clip,
                                    style: TextStyle(
                                      fontSize: 9,
                                      height: 1,
                                      color: colors.onPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PianoRollGridPainter extends CustomPainter {
  const _PianoRollGridPainter({
    required this.minPitch,
    required this.maxPitch,
    required this.ticksPerBar,
    required this.color,
    required this.darkRowColor,
  });

  final int minPitch, maxPitch, ticksPerBar;
  final Color color, darkRowColor;

  @override
  void paint(Canvas canvas, Size size) {
    const rowHeight = 14.0;
    final rowPaint = Paint()..color = darkRowColor.withValues(alpha: .22);
    final gridPaint = Paint()
      ..color = color.withValues(alpha: .55)
      ..strokeWidth = 1;
    for (var pitch = minPitch; pitch <= maxPitch; pitch++) {
      if (pitch % 12 == 1 ||
          pitch % 12 == 3 ||
          pitch % 12 == 6 ||
          pitch % 12 == 8 ||
          pitch % 12 == 10) {
        final y = ((maxPitch - pitch) * rowHeight).toDouble();
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, rowHeight), rowPaint);
      }
      final y = ((maxPitch - pitch + 1) * rowHeight).toDouble();
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    final barWidth = 96.0;
    final barCount = (size.width / barWidth).ceil();
    for (var bar = 0; bar <= barCount; bar++) {
      final x = (bar * barWidth).toDouble();
      gridPaint.strokeWidth = 1.3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      for (var beat = 1; beat < 4; beat++) {
        final beatX = (x + barWidth * beat / 4).toDouble();
        gridPaint.strokeWidth = .55;
        canvas.drawLine(
          Offset(beatX, 0),
          Offset(beatX, size.height),
          gridPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PianoRollGridPainter old) =>
      old.minPitch != minPitch ||
      old.maxPitch != maxPitch ||
      old.ticksPerBar != ticksPerBar ||
      old.color != color ||
      old.darkRowColor != darkRowColor;
}
