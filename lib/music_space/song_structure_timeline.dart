import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'song_project.dart';

class SongStructureTimeline extends StatelessWidget {
  const SongStructureTimeline({
    super.key,
    required this.sections,
    required this.bpm,
    required this.playheadPosition,
    required this.playing,
    required this.ticksPerBar,
    required this.onAdd,
    required this.onGenerate,
    required this.onEdit,
    required this.onRemove,
    required this.onMove,
  });

  final List<SongSection> sections;
  final int bpm;
  final ValueListenable<int> playheadPosition;
  final bool playing;
  final int ticksPerBar;
  final VoidCallback onAdd;
  final VoidCallback onGenerate;
  final ValueChanged<SongSection> onEdit;
  final ValueChanged<String> onRemove;
  final void Function(String id, int offset) onMove;

  static String roleLabel(SongSectionRole role) => switch (role) {
    SongSectionRole.intro => 'Інтро',
    SongSectionRole.verse => 'Куплет',
    SongSectionRole.preChorus => 'Передприспів',
    SongSectionRole.chorus => 'Приспів',
    SongSectionRole.postChorus => 'Післяприспів',
    SongSectionRole.transition => 'Перехід',
    SongSectionRole.bridge => 'Брідж',
    SongSectionRole.instrumental => 'Інструментал',
    SongSectionRole.breakdown => 'Брейкдаун',
    SongSectionRole.finalChorus => 'Фінальний приспів',
    SongSectionRole.outro => 'Аутро',
    SongSectionRole.custom => 'Секція',
  };

  @override
  Widget build(BuildContext context) {
    final totalBars = sections.fold<int>(
      0,
      (sum, section) =>
          sum +
          section.segments.fold<int>(
            0,
            (segmentSum, segment) => segmentSum + segment.durationBars,
          ),
    );
    var sectionStartTick = 0;
    final sectionCards = <Widget>[];
    for (var index = 0; index < sections.length; index++) {
      final section = sections[index];
      sectionCards.add(
        _SectionCard(
          key: ValueKey(section.id),
          section: section,
          index: index,
          count: sections.length,
          bpm: bpm,
          sectionStartTick: sectionStartTick,
          ticksPerBar: ticksPerBar,
          playheadPosition: playheadPosition,
          playing: playing,
          onEdit: () => onEdit(section),
          onRemove: () => onRemove(section.id),
          onMove: (offset) => onMove(section.id, offset),
        ),
      );
      sectionStartTick += section.segments.fold<int>(
        0,
        (sum, segment) => sum + segment.durationBars * ticksPerBar,
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.account_tree_outlined),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'ТАЙМЛАЙН КОМПОЗИЦІЇ',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: .8,
                    ),
                  ),
                ),
                Text(
                  '$totalBars тактів',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                IconButton(
                  tooltip: 'Перегенерувати структуру',
                  onPressed: onGenerate,
                  icon: const Icon(Icons.auto_awesome),
                ),
                IconButton(
                  tooltip: 'Додати секцію',
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            Text(
              'Послідовність музичних частин від вступу до завершення.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (sections.isEmpty)
              const Text('Додай першу секцію композиції.')
            else
              ...sectionCards,
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    super.key,
    required this.section,
    required this.index,
    required this.count,
    required this.bpm,
    required this.sectionStartTick,
    required this.ticksPerBar,
    required this.playheadPosition,
    required this.playing,
    required this.onEdit,
    required this.onRemove,
    required this.onMove,
  });

  final SongSection section;
  final int index, count, bpm, sectionStartTick, ticksPerBar;
  final ValueListenable<int> playheadPosition;
  final bool playing;
  final VoidCallback onEdit, onRemove;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) {
    final sectionBars = section.segments.fold<int>(
      0,
      (sum, segment) => sum + segment.durationBars,
    );
    final sectionTicks = sectionBars * ticksPerBar;
    final profile = section.profile;
    return ValueListenableBuilder<int>(
      valueListenable: playheadPosition,
      builder: (context, tick, _) {
        var segmentStart = sectionStartTick;
        var activeSegment = -1;
        if (playing &&
            tick >= sectionStartTick &&
            tick < sectionStartTick + sectionTicks) {
          for (var i = 0; i < section.segments.length; i++) {
            final end =
                segmentStart + section.segments[i].durationBars * ticksPerBar;
            if (tick >= segmentStart && tick < end) {
              activeSegment = i;
              break;
            }
            segmentStart = end;
          }
        }
        final colors = Theme.of(context).colorScheme;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: playing && activeSegment >= 0
                ? colors.secondaryContainer.withValues(alpha: .55)
                : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: playing && activeSegment >= 0
                  ? colors.primary
                  : colors.outlineVariant,
              width: playing && activeSegment >= 0 ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 4, 0),
                child: Row(
                  children: [
                    Container(
                      width: 27,
                      height: 27,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${SongStructureTimeline.roleLabel(section.role)} · $sectionBars тактів',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Вище',
                      visualDensity: VisualDensity.compact,
                      onPressed: index == 0 ? null : () => onMove(-1),
                      icon: const Icon(Icons.keyboard_arrow_up),
                    ),
                    IconButton(
                      tooltip: 'Нижче',
                      visualDensity: VisualDensity.compact,
                      onPressed: index == count - 1 ? null : () => onMove(1),
                      icon: const Icon(Icons.keyboard_arrow_down),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Дії із секцією',
                      onSelected: (value) {
                        if (value == 'edit') onEdit();
                        if (value == 'remove') onRemove();
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Редагувати')),
                        PopupMenuItem(value: 'remove', child: Text('Видалити')),
                      ],
                    ),
                  ],
                ),
              ),
              Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  key: PageStorageKey<String>('section-segments-${section.id}'),
                  tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                  childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  title: Text(
                    'Сегменти · ${section.segments.length}',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  children: [
                    for (
                      var segmentIndex = 0;
                      segmentIndex < section.segments.length;
                      segmentIndex++
                    )
                      _SegmentCard(
                        segment: section.segments[segmentIndex],
                        bpm: bpm,
                        active: playing && activeSegment == segmentIndex,
                        profile: profile,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SegmentCard extends StatelessWidget {
  const _SegmentCard({
    required this.segment,
    required this.bpm,
    required this.active,
    required this.profile,
  });

  final MusicalSegment segment;
  final int bpm;
  final bool active;
  final SectionGenerationProfile profile;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: active
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: active ? Border.all(color: colors.primary, width: 1.5) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                active ? Icons.graphic_eq : Icons.segment,
                size: 16,
                color: active ? colors.primary : null,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  segment.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '${segment.durationBars} тактів',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'ГАРМОНІЯ',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: .7,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            segment.harmony.isEmpty
                ? 'Гармонію не задано'
                : segment.harmony.map((event) => event.chord).join('  →  '),
            style: const TextStyle(fontWeight: FontWeight.w600),
            softWrap: true,
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              _metric(context, Icons.piano, '${segment.harmony.length} акорди'),
              _metric(context, Icons.speed, '$bpm BPM'),
              if (profile.energy != null)
                _metric(
                  context,
                  Icons.bolt,
                  'Енергія ${(profile.energy! * 100).round()}%',
                ),
              if (profile.tension != null)
                _metric(
                  context,
                  Icons.trending_up,
                  'Напруга ${(profile.tension! * 100).round()}%',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metric(BuildContext context, IconData icon, String value) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13),
            const SizedBox(width: 4),
            Text(value, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      );
}
