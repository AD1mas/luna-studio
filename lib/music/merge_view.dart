import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'book.dart';
import 'merge.dart';

class SongMergePage extends StatefulWidget {
  final Song local;
  final Song incoming;
  final Song? base;

  const SongMergePage({
    super.key,
    required this.local,
    required this.incoming,
    this.base,
  });

  @override
  State<SongMergePage> createState() => _SongMergePageState();
}

class _SongMergePageState extends State<SongMergePage>
    with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 3, vsync: this);
  late final result = widget.base == null
      ? null
      : mergeSongs(widget.base!, widget.local, widget.incoming);
  late Song chosen = result?.merged ?? widget.local;
  late final title = TextEditingController(text: chosen.title);
  late final body = TextEditingController(text: chosen.body);
  late final memo = TextEditingController(text: chosen.memo);
  bool get canMerge => widget.base != null;

  @override
  void dispose() {
    tabs.dispose();
    title.dispose();
    body.dispose();
    memo.dispose();
    super.dispose();
  }

  void select(Song source) {
    setState(() {
      chosen = source;
      title.text = source.title;
      body.text = source.body;
      memo.text = source.memo;
    });
    tabs.animateTo(2);
  }

  void chooseConflict(MergeConflict conflict, bool useLocal) {
    final value = useLocal ? conflict.local : conflict.incoming;
    setState(() {
      switch (conflict.field) {
        case 'Назва':
          title.text = value;
          break;
        case 'Нотатки':
          memo.text = value;
          break;
        case 'Тональність':
          chosen.shift = int.parse(value);
          break;
        case 'Темп':
          chosen.bpm = int.parse(value);
          break;
        case 'Чисельник розміру':
          chosen.meterNumerator = int.parse(value);
          break;
        case 'Знаменник розміру':
          chosen.meterDenominator = int.parse(value);
          break;
        case 'Тип ритму':
          chosen.rhythmType = value;
          break;
        case 'Патерн ритму':
          chosen.rhythmPattern = value.isEmpty ? [] : value.split('|');
          break;
        case 'Ритми частин':
          chosen.sectionRhythms = Map<String, dynamic>.from(
            jsonDecode(value) as Map,
          );
          break;
        case 'Структура сегментів':
          chosen.segments = value == 'null'
              ? null
              : Map<String, dynamic>.from(jsonDecode(value) as Map);
          chosen.syncSegmentBody();
          body.text = chosen.body;
          break;
      }
    });
  }

  void save() {
    Navigator.pop(
      context,
      Song(
        title.text.trim(),
        body.text,
        memo.text,
        shift: chosen.shift,
        bpm: chosen.bpm,
        meterNumerator: chosen.meterNumerator,
        meterDenominator: chosen.meterDenominator,
        rhythmType: chosen.rhythmType,
        genre: chosen.genre,
        keyRoot: chosen.keyRoot,
        keyMode: chosen.keyMode,
        rhythmPattern: [...chosen.rhythmPattern],
        sectionRhythms: Map<String, dynamic>.from(chosen.sectionRhythms),
        segments: chosen.segments,
      ),
    );
  }

  Widget preview(Song song) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(song.title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(
        '${song.bpm} BPM · ${song.meterNumerator}/${song.meterDenominator} · тон ${song.shift}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 16),
      SelectableText(
        song.renderedBody.isEmpty ? 'Порожній текст' : song.renderedBody,
      ),
      if (song.memo.isNotEmpty) ...[
        const Divider(height: 28),
        Text('Нотатки', style: Theme.of(context).textTheme.titleSmall),
        SelectableText(song.memo),
      ],
      const SizedBox(height: 24),
      FilledButton.icon(
        onPressed: () => select(song),
        icon: const Icon(Icons.copy_all_outlined),
        label: const Text('Використати цю версію'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final conflicts = result?.conflicts ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Порівняння композицій'),
        bottom: TabBar(
          controller: tabs,
          isScrollable: true,
          tabs: const [
            Tab(text: 'Моя версія'),
            Tab(text: 'Надійшла'),
            Tab(text: 'Об’єднання'),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!canMerge)
              const MaterialBanner(
                content: Text(
                  'Спільної базової редакції немає. Автоматичне злиття вимкнено — обери одну версію або відредагуй третю вручну.',
                ),
                actions: [SizedBox.shrink()],
              )
            else if (conflicts.isNotEmpty)
              MaterialBanner(
                content: Text(
                  'Неузгоджених змін: ${conflicts.length}. Початковий варіант об’єднання зберігає твої зміни в конфліктних місцях. Перевір результат.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => tabs.animateTo(2),
                    child: const Text('Переглянути'),
                  ),
                ],
              )
            else
              const MaterialBanner(
                content: Text(
                  'Зміни з обох редакцій можна об’єднати автоматично. Перевір результат перед збереженням.',
                ),
                actions: [SizedBox.shrink()],
              ),
            Expanded(
              child: TabBarView(
                controller: tabs,
                children: [
                  preview(widget.local),
                  preview(widget.incoming),
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      TextField(
                        controller: title,
                        decoration: const InputDecoration(labelText: 'Назва'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: body,
                        minLines: 12,
                        maxLines: null,
                        readOnly: chosen.usesSegments,
                        keyboardType: TextInputType.multiline,
                        decoration: InputDecoration(
                          labelText: 'Об’єднаний текст',
                          helperText: chosen.usesSegments
                              ? 'Текст формується зі структури сегментів. Обери версію структури в конфліктах вище.'
                              : null,
                          alignLabelWithHint: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: memo,
                        minLines: 2,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Нотатки',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      if (canMerge && conflicts.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text(
                          'Конфліктні поля',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        for (final conflict in conflicts)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    conflict.field,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text('Було: ${conflict.base}'),
                                  Text('Моє: ${conflict.local}'),
                                  Text('Надійшло: ${conflict.incoming}'),
                                  if (conflict.field != 'Текст')
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        TextButton(
                                          onPressed: () =>
                                              chooseConflict(conflict, true),
                                          child: const Text('Залишити моє'),
                                        ),
                                        TextButton(
                                          onPressed: () =>
                                              chooseConflict(conflict, false),
                                          child: const Text('Взяти нове'),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                      ExpansionTile(
                        title: const Text('Структура JSON'),
                        subtitle: const Text('Дані, які реально зберігає Luna'),
                        children: [
                          for (final entry in [
                            ('Моя версія', widget.local),
                            ('Надійшла', widget.incoming),
                            if (widget.base != null) ('Базова', widget.base!),
                          ])
                            ExpansionTile(
                              title: Text(entry.$1),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: SelectableText(
                                    const JsonEncoder.withIndent(
                                      '  ',
                                    ).convert(entry.$2.toJson()),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                      if (canMerge)
                        ExpansionTile(
                          title: const Text('Спільна базова редакція'),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: SelectableText(widget.base!.body),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Скасувати'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: save,
                      icon: const Icon(Icons.check),
                      label: const Text('Зберегти результат'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
