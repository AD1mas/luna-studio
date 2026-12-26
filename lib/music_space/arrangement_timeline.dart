import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import '../shared/palette.dart';

import 'arrangement.dart';
import 'song_project.dart';

class ArrangementTimeline extends StatelessWidget {
  const ArrangementTimeline({
    super.key,
    this.title = 'ТАЙМЛАЙН КОМПОЗИЦІЇ',
    required this.arrangement,
    required this.sections,
    required this.chordTokens,
    required this.meter,
    required this.meterDenominator,
    required this.chordsConfirmed,
    required this.arrangementDirty,
    required this.playheadPosition,
    required this.onSeek,
    required this.defaultTracks,
    required this.trackColor,
  });

  final String title;
  final MusicArrangement? arrangement;
  final List<SongSection> sections;
  final List<String> chordTokens;
  final int meter;
  final int meterDenominator;
  final bool chordsConfirmed;
  final bool arrangementDirty;
  final ValueListenable<int> playheadPosition;
  final ValueChanged<int> onSeek;
  final List<ArrangementTrack> defaultTracks;
  final Color Function(ArrangementTrackKind kind) trackColor;

  @override
  Widget build(BuildContext context) {
    final current = arrangement;
    final previewStepsPerBeat =
        16 ~/ (current?.meterDenominator ?? meterDenominator);
    if (current == null) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.view_timeline_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        letterSpacing: .8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    'Очікує генерації',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Тут ти зможеш бачити й змінювати розміщення кожної партії.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (sections.isNotEmpty)
                _sectionMarkerStrip(
                  context,
                  sections,
                  sections.fold<int>(
                    0,
                    (sum, section) =>
                        sum +
                        section.segments.fold<int>(
                          0,
                          (s, segment) => s + segment.durationBars,
                        ),
                  ),
                  sections.fold<int>(
                        0,
                        (sum, section) =>
                            sum +
                            section.segments.fold<int>(
                              0,
                              (s, segment) => s + segment.durationBars,
                            ),
                      ) *
                      96.0,
                ),
              const SizedBox(height: 10),
              if (chordTokens.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 62,
                        child: Text(
                          'АКОРДИ',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final chord in chordTokens)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  chord,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Container(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: 62),
                        for (var beat = 1; beat <= meter; beat++)
                          Expanded(
                            child: Center(
                              child: Text(
                                '$beat',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    for (final track in defaultTracks)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 62,
                              child: Text(
                                track.name,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                            Expanded(
                              child: Row(
                                children: [
                                  for (var beat = 0; beat < meter; beat++)
                                    Expanded(
                                      child: Row(
                                        children: [
                                          for (
                                            var step = 0;
                                            step < previewStepsPerBeat;
                                            step++
                                          )
                                            Expanded(
                                              child: Container(
                                                height: 25,
                                                margin:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: .5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: trackColor(track.kind)
                                                      .withValues(
                                                        alpha: step == 0
                                                            ? .16
                                                            : .07,
                                                      ),
                                                  border: Border(
                                                    left: BorderSide(
                                                      color:
                                                          trackColor(
                                                            track.kind,
                                                          ).withValues(
                                                            alpha: step == 0
                                                                ? .38
                                                                : .14,
                                                          ),
                                                    ),
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.touch_app_outlined,
                    size: 17,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      chordsConfirmed
                          ? 'Композиція готова до генерації.'
                          : 'Підтверди гармонію та створи повну композицію.',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final stepsPerBar = current.meterNumerator * 16 ~/ current.meterDenominator;
    final stepsPerBeat = 16 ~/ current.meterDenominator;
    final barCount =
        ((current.loopEndTick - current.loopStartTick) / current.ticksPerBar)
            .ceil();
    final timelineWidth = barCount * 96.0;
    final mutableNotesByTrack = <String, List<ArrangementNote>>{
      for (final track in current.tracks) track.id: <ArrangementNote>[],
    };
    for (final note in current.notes) {
      mutableNotesByTrack[note.trackId]?.add(note);
    }
    final notesByTrack = {
      for (final entry in mutableNotesByTrack.entries)
        entry.key: List<ArrangementNote>.unmodifiable(entry.value),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.view_timeline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      letterSpacing: .8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '${current.notes.length} подій',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              arrangementDirty
                  ? 'Параметри змінилися. Створи композицію повторно, щоб застосувати їх.'
                  : 'Горизонтальна сітка: такти → долі → шістнадцяті. Прокручуй, щоб оглянути весь сегмент.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 76,
                  child: Column(
                    children: [
                      SizedBox(height: sections.isEmpty ? 22 : 56),
                      for (final track in current.tracks)
                        SizedBox(
                          height: 34,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              track.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: timelineWidth,
                      child: Column(
                        children: [
                          if (sections.isNotEmpty)
                            _sectionMarkerStrip(
                              context,
                              sections,
                              sections.fold<int>(
                                0,
                                (sum, section) =>
                                    sum +
                                    section.segments.fold<int>(
                                      0,
                                      (s, segment) => s + segment.durationBars,
                                    ),
                              ),
                              timelineWidth,
                            ),
                          SizedBox(
                            height: 22,
                            child: Row(
                              children: [
                                for (var bar = 0; bar < barCount; bar++)
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        'Такт ${bar + 1}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTapUp: (details) {
                              final fraction =
                                  (details.localPosition.dx / timelineWidth)
                                      .clamp(0.0, 1.0);
                              onSeek(
                                current.loopStartTick +
                                    (fraction *
                                            (current.loopEndTick -
                                                current.loopStartTick))
                                        .round(),
                              );
                            },
                            child: SizedBox(
                              height: current.tracks.length * 34.0,
                              child: Stack(
                                children: [
                                  Column(
                                    children: [
                                      for (final track in current.tracks)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 2,
                                          ),
                                          child: SizedBox(
                                            height: 32,
                                            child: RepaintBoundary(
                                              child: CustomPaint(
                                                size: Size(timelineWidth, 32),
                                                painter: _TrackLanePainter(
                                                  notes:
                                                      notesByTrack[track.id] ??
                                                      const <ArrangementNote>[],
                                                  loopStart:
                                                      current.loopStartTick,
                                                  loopEnd: current.loopEndTick,
                                                  ticksPerBar:
                                                      current.ticksPerBar,
                                                  stepsPerBar: stepsPerBar,
                                                  stepsPerBeat: stepsPerBeat,
                                                  color: trackColor(track.kind),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  Positioned.fill(
                                    child: ValueListenableBuilder<int>(
                                      valueListenable: playheadPosition,
                                      builder: (context, tick, _) =>
                                          RepaintBoundary(
                                            child: CustomPaint(
                                              painter: _PlayheadPainter(
                                                loopStart:
                                                    current.loopStartTick,
                                                loopEnd: current.loopEndTick,
                                                playheadTick: tick,
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                                ],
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
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.swipe,
                  size: 16,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Поточний перегляд показує події. Редагування розміщення буде наступним UI-кроком.',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Widget _sectionMarkerStrip(
  BuildContext context,
  List<SongSection> sections,
  int totalBars,
  double timelineWidth,
) {
  if (sections.isEmpty || totalBars <= 0) return const SizedBox.shrink();
  final colors = Theme.of(context).colorScheme;
  return SizedBox(
    height: 34,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: timelineWidth,
        child: Row(
          children: [
            for (final section in sections)
              Expanded(
                flex: section.segments
                    .fold<int>(0, (sum, segment) => sum + segment.durationBars)
                    .clamp(1, 128)
                    .toInt(),
                child: Container(
                  height: 29,
                  margin: const EdgeInsets.only(right: 3),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    section.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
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

class _TrackLanePainter extends CustomPainter {
  final List<ArrangementNote> notes;
  final int loopStart, loopEnd, ticksPerBar, stepsPerBar, stepsPerBeat;
  final Color color;
  const _TrackLanePainter({
    required this.notes,
    required this.loopStart,
    required this.loopEnd,
    required this.ticksPerBar,
    required this.stepsPerBar,
    required this.stepsPerBeat,
    required this.color,
  });
  @override
  void paint(Canvas canvas, Size size) {
    final total = (loopEnd - loopStart).clamp(1, 1 << 30).toDouble();
    final background = Paint()..color = color.withValues(alpha: .09);
    final grid = Paint()
      ..color = color.withValues(alpha: .24)
      ..strokeWidth = 1;
    final events = Paint()..color = color;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5)),
      background,
    );
    final stepCount = ((loopEnd - loopStart) / ticksPerBar * stepsPerBar)
        .ceil();
    for (var step = 0; step <= stepCount; step++) {
      final tick = loopStart + (step * ticksPerBar / stepsPerBar).round();
      if (tick > loopEnd) continue;
      final x = (tick - loopStart) / total * size.width;
      final isBar = step % stepsPerBar == 0;
      final isBeat = step % stepsPerBeat == 0;
      grid.strokeWidth = isBar
          ? 1.4
          : isBeat
          ? 1.0
          : .5;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (final note in notes) {
      final left = (note.startTick - loopStart) / total * size.width;
      final right =
          (note.startTick + note.durationTicks - loopStart) /
          total *
          size.width;
      final rect = Rect.fromLTWH(
        left.clamp(0.0, size.width).toDouble(),
        size.height * .2,
        (right - left).clamp(2.0, size.width).toDouble(),
        size.height * .6,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        events,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrackLanePainter old) =>
      old.notes != notes ||
      old.loopStart != loopStart ||
      old.loopEnd != loopEnd ||
      old.ticksPerBar != ticksPerBar ||
      old.stepsPerBar != stepsPerBar ||
      old.stepsPerBeat != stepsPerBeat ||
      old.color != color;
}

class _PlayheadPainter extends CustomPainter {
  const _PlayheadPainter({
    required this.loopStart,
    required this.loopEnd,
    required this.playheadTick,
  });

  final int loopStart;
  final int loopEnd;
  final int playheadTick;

  @override
  void paint(Canvas canvas, Size size) {
    final total = (loopEnd - loopStart).clamp(1, 1 << 30).toDouble();
    final x = (playheadTick - loopStart) / total * size.width;
    if (x < 0 || x > size.width) return;
    final cursor = Paint()
      ..color = LunaPalette.playhead
      ..strokeWidth = 2;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), cursor);
  }

  @override
  bool shouldRepaint(covariant _PlayheadPainter old) =>
      old.loopStart != loopStart ||
      old.loopEnd != loopEnd ||
      old.playheadTick != playheadTick;
}
