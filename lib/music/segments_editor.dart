import 'package:material_ui/material_ui.dart';

import 'book.dart';

class SongSegmentsEditor extends StatefulWidget {
  final Song song;
  const SongSegmentsEditor({super.key, required this.song});

  @override
  State<SongSegmentsEditor> createState() => _SongSegmentsEditorState();
}

class _SongSegmentsEditorState extends State<SongSegmentsEditor> {
  late final definitions = <String, Map<String, dynamic>>{
    for (final entry in widget.song.segmentDefinitions.entries)
      entry.key: Map<String, dynamic>.from(entry.value),
  };
  late final order = <String>[
    for (final item in widget.song.segmentOrder) item['id'] as String,
  ];

  int countOf(String id) => order.where((item) => item == id).length;

  Song result() {
    final data = <String, dynamic>{
      'version': 1,
      'definitions': definitions,
      'order': [
        for (final id in order) {'type': 'segment', 'id': id},
      ],
    };
    return Song(
      widget.song.title,
      renderSegmentBody(data),
      widget.song.memo,
      shift: widget.song.shift,
      bpm: widget.song.bpm,
      meterNumerator: widget.song.meterNumerator,
      meterDenominator: widget.song.meterDenominator,
      rhythmType: widget.song.rhythmType,
      genre: widget.song.genre,
      keyRoot: widget.song.keyRoot,
      keyMode: widget.song.keyMode,
      rhythmPattern: [...widget.song.rhythmPattern],
      sectionRhythms: Map<String, dynamic>.from(widget.song.sectionRhythms),
      segments: data,
    );
  }

  Future<void> editDefinition(String id) async {
    final definition = definitions[id]!;
    final name = TextEditingController(text: definition['name'] as String);
    final body = TextEditingController(text: definition['body'] as String);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Редагувати «${definition['name']}»'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Назва частини'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: body,
                minLines: 7,
                maxLines: 14,
                decoration: const InputDecoration(
                  labelText: 'Текст та акорди',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Зміни тут оновлять кожне використання цієї частини в пісні.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Зберегти'),
          ),
        ],
      ),
    );
    if (saved == true && mounted && name.text.trim().isNotEmpty) {
      setState(() {
        definitions[id] = {'name': name.text.trim(), 'body': body.text};
      });
    }
    name.dispose();
    body.dispose();
  }

  Future<void> addDefinition() async {
    final name = TextEditingController();
    final body = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Нова частина пісні'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Назва'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: body,
                minLines: 5,
                maxLines: 12,
                decoration: const InputDecoration(
                  labelText: 'Текст та акорди',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Додати'),
          ),
        ],
      ),
    );
    if (saved == true &&
        mounted &&
        name.text.trim().isNotEmpty &&
        definitions.length < 100 &&
        order.length < 500) {
      setState(() {
        final id = 'segment_${DateTime.now().microsecondsSinceEpoch}';
        definitions[id] = {'name': name.text.trim(), 'body': body.text};
        order.add(id);
      });
    }
    name.dispose();
    body.dispose();
  }

  Future<void> reuseExisting() async {
    if (definitions.isEmpty) return;
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Вставити повтор частини'),
        children: [
          for (final entry in definitions.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text(
                '${entry.value['name']} · повторів: ${countOf(entry.key)}',
              ),
            ),
        ],
      ),
    );
    if (selected != null && mounted && order.length < 500) {
      setState(() => order.add(selected));
    }
  }

  void detach(int index) {
    if (definitions.length >= 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Досягнуто ліміту 100 частин.')),
      );
      return;
    }
    final oldId = order[index];
    final original = definitions[oldId]!;
    final id = 'detached_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      definitions[id] = {
        'name': '${original['name']} · окрема версія',
        'body': original['body'],
      };
      order[index] = id;
    });
  }

  void removeOccurrence(int index) {
    final id = order[index];
    if (order.length <= 1) return;
    setState(() {
      order.removeAt(index);
      if (!order.contains(id)) definitions.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Структура пісні'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, result()),
          child: const Text('Готово'),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Text(
            'Кожна частина зберігається один раз. Додавай її повторно в потрібному місці. Редагування частини змінює всі її повтори; «Від’єднати» створює незалежну копію лише для вибраного входження.',
          ),
        ),
        Expanded(
          child: order.isEmpty
              ? const Center(child: Text('Додай першу частину пісні.'))
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  itemCount: order.length,
                  onReorderItem: (oldIndex, newIndex) {
                    setState(() {
                      final item = order.removeAt(oldIndex);
                      order.insert(newIndex, item);
                    });
                  },
                  itemBuilder: (context, index) {
                    final id = order[index];
                    final definition = definitions[id]!;
                    final repeats = countOf(id);
                    return Card(
                      key: ValueKey('$index:$id'),
                      child: ListTile(
                        leading: SizedBox(
                          width: 52,
                          height: 72,
                          child: Center(
                            child: ReorderableDragStartListener(
                              index: index,
                              child: const Icon(Icons.drag_handle, size: 26),
                            ),
                          ),
                        ),
                        title: Text(definition['name'] as String),
                        subtitle: Text(
                          '${repeats > 1 ? 'Спільна частина · $repeats використань' : 'Окреме використання'}\n'
                          '${(definition['body'] as String).replaceAll('\n', ' ')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        isThreeLine: true,
                        onTap: () => editDefinition(id),
                        trailing: PopupMenuButton<String>(
                          onSelected: (action) {
                            if (action == 'edit') editDefinition(id);
                            if (action == 'detach') detach(index);
                            if (action == 'remove') removeOccurrence(index);
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Редагувати всі повтори'),
                            ),
                            if (repeats > 1)
                              const PopupMenuItem(
                                value: 'detach',
                                child: Text('Від’єднати цей повтор'),
                              ),
                            if (order.length > 1)
                              const PopupMenuItem(
                                value: 'remove',
                                child: Text('Прибрати з порядку пісні'),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: definitions.length >= 100 || order.length >= 500
                      ? null
                      : addDefinition,
                  icon: const Icon(Icons.add),
                  label: const Text('Нова частина'),
                ),
                OutlinedButton.icon(
                  onPressed: definitions.isEmpty || order.length >= 500
                      ? null
                      : reuseExisting,
                  icon: const Icon(Icons.repeat),
                  label: const Text('Повторити частину'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
