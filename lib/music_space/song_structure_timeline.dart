import 'package:material_ui/material_ui.dart';

import 'song_project.dart';

class SongStructureTimeline extends StatelessWidget {
  const SongStructureTimeline({
    super.key,
    required this.sections,
    required this.bpm,
    required this.onAdd,
    required this.onEdit,
    required this.onRemove,
    required this.onMove,
  });

  final List<SongSection> sections;
  final int bpm;
  final VoidCallback onAdd;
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
      (sum, section) => sum + section.segments.fold<int>(
        0, (segmentSum, segment) => segmentSum + segment.durationBars,
      ),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.account_tree_outlined),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('ТАЙМЛАЙН КОМПОЗИЦІЇ',
                    style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .8)),
                ),
                Text('$totalBars тактів', style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Додати секцію',
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('Послідовність музичних частин від вступу до завершення.',
              style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            if (sections.isEmpty)
              const Text('Додай першу секцію композиції.')
            else
              for (var index = 0; index < sections.length; index++)
                _SectionCard(
                  key: ValueKey(sections[index].id),
                  section: sections[index],
                  index: index,
                  count: sections.length,
                  bpm: bpm,
                  onEdit: () => onEdit(sections[index]),
                  onRemove: () => onRemove(sections[index].id),
                  onMove: (offset) => onMove(sections[index].id, offset),
                ),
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
    required this.onEdit,
    required this.onRemove,
    required this.onMove,
  });

  final SongSection section;
  final int index, count, bpm;
  final VoidCallback onEdit, onRemove;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) {
    final bars = section.segments.fold<int>(0, (sum, item) => sum + item.durationBars);
    final profile = section.profile;
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text('${index + 1}', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(section.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${SongStructureTimeline.roleLabel(section.role)} · $bars тактів',
                      style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
              IconButton(tooltip: 'Вище', onPressed: index == 0 ? null : () => onMove(-1), icon: const Icon(Icons.keyboard_arrow_up)),
              IconButton(tooltip: 'Нижче', onPressed: index == count - 1 ? null : () => onMove(1), icon: const Icon(Icons.keyboard_arrow_down)),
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
          const SizedBox(height: 8),
          for (final segment in section.segments) ...[
            if (section.segments.length > 1) ...[
              const Divider(height: 12),
              Text(segment.name, style: Theme.of(context).textTheme.labelMedium),
            ],
            Text('ГАРМОНІЯ', style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800, letterSpacing: .7)),
            const SizedBox(height: 3),
            Text('${segment.harmony.length} акорди · ${segment.harmony.isEmpty ? 'гармонію не задано' : segment.harmony.map((event) => event.chord).join('  →  ')}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 7),
            Wrap(
              spacing: 7,
              runSpacing: 5,
              children: [
                _metric(context, Icons.speed, '$bpm BPM'),
                _metric(context, Icons.view_week_outlined, '${segment.durationBars} тактів'),
                if (profile.energy != null) _metric(context, Icons.bolt, 'Енергія ${(profile.energy! * 100).round()}%'),
                if (profile.tension != null) _metric(context, Icons.trending_up, 'Напруга ${(profile.tension! * 100).round()}%'),
              ],
            ),
          ],

        ],
      ),
    );
  }

  Widget _metric(BuildContext context, IconData icon, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 13), const SizedBox(width: 4),
      Text(value, style: Theme.of(context).textTheme.labelSmall),
    ]),
  );
}
