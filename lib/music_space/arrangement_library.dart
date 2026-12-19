import 'package:material_ui/material_ui.dart';

import 'arrangement.dart';

class ArrangementEventsPanel extends StatelessWidget {
  const ArrangementEventsPanel({
    super.key,
    required this.arrangement,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.midiName,
  });

  final MusicArrangement? arrangement;
  final VoidCallback onAdd;
  final ValueChanged<ArrangementNote> onEdit;
  final ValueChanged<ArrangementNote> onDelete;
  final String Function(int midi) midiName;

  @override
  Widget build(BuildContext context) {
    final current = arrangement;
    if (current == null) return const SizedBox.shrink();
    final trackNames = {
      for (final track in current.tracks) track.id: track.name,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.edit_note),
        title: const Text('Деталі музичних подій'),
        subtitle: Text('${current.notes.length} подій · додаткове редагування'),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Додати подію'),
            ),
          ),
          for (final note in current.notes.take(40))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${trackNames[note.trackId] ?? 'Доріжка'} · ${midiName(note.midi)}',
              ),
              subtitle: Text(
                'Тактова позиція: ${note.startTick} ticks · довжина ${note.durationTicks}',
              ),
              onTap: () => onEdit(note),
              trailing: IconButton(
                tooltip: 'Видалити подію',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => onDelete(note),
              ),
            ),
          if (current.notes.length > 40) const Text('Показано перші 40 подій.'),
        ],
      ),
    );
  }
}

class BackingLibraryPanel extends StatelessWidget {
  const BackingLibraryPanel({
    super.key,
    required this.loading,
    required this.savedArrangements,
    required this.currentArrangementId,
    required this.canCopy,
    required this.onRestore,
    required this.onDelete,
    required this.onCopy,
    required this.onImport,
  });

  final bool loading;
  final List<MusicArrangement> savedArrangements;
  final String? currentArrangementId;
  final bool canCopy;
  final ValueChanged<MusicArrangement> onRestore;
  final ValueChanged<MusicArrangement> onDelete;
  final VoidCallback onCopy;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      leading: const Icon(Icons.library_music),
      title: const Text('Мої бекінги'),
      subtitle: Text(
        loading
            ? 'Завантаження…'
            : '${savedArrangements.length} збережених послідовностей',
      ),
      children: [
        if (savedArrangements.isEmpty && !loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Збережені бекінги з’являться тут.'),
          ),
        for (final saved in savedArrangements)
          ListTile(
            leading: Icon(
              currentArrangementId == saved.id
                  ? Icons.radio_button_checked
                  : Icons.music_note,
              color: currentArrangementId == saved.id
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            title: Text(saved.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Жанр · ${_backingGenreLabel(saved.generatorStyle)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Тональність · ${_backingKeyLabel(saved)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                Text(
                  '${saved.sourceChords.join(' · ')} · ${saved.bpm} BPM · ${saved.notes.length} подій',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            onTap: () => onRestore(saved),
            trailing: IconButton(
              tooltip: 'Видалити бекінг',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => onDelete(saved),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Wrap(
            spacing: 8,
            children: [
              if (canCopy)
                TextButton.icon(
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy),
                  label: const Text('Копіювати JSON'),
                ),
              TextButton.icon(
                onPressed: onImport,
                icon: const Icon(Icons.input),
                label: const Text('Імпортувати послідовність'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _backingGenreLabel(String? genre) => switch (genre) {
  'acoustic' => 'Акустика',
  'rock' => 'Рок',
  'ballad' => 'Балада',
  'blues' => 'Блюз',
  null || '' => 'Не задано',
  _ => genre,
};

String _backingKeyLabel(MusicArrangement arrangement) {
  const roots = [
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
  final root = arrangement.keyRoot;
  final mode = arrangement.keyMode;
  if (root == null || mode == null || root < 0 || root > 11) {
    return 'Не задана';
  }
  return '${roots[root]} ${mode == MusicalMode.major ? 'мажор' : 'мінор'}';
}
