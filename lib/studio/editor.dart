import '../shared/appearance.dart';
import '../shared/art.dart';
import 'package:material_ui/material_ui.dart';
import '../music/book.dart';
import '../music/chord_layer.dart';
import '../library/vault.dart';
import '../library/models.dart';
import 'dart:async';
import '../music/music.dart';
import '../music/score.dart';
import '../music/segments_editor.dart';
import '../music_space/arrangement.dart';

// Keep text and selection offsets intact when the offline font lacks accidentals.
class ScoreController extends TextEditingController {
  ScoreController({super.text});
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing && value.isComposingRangeValid)
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    final colors = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in token.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(text: readableNotes(text.substring(cursor, match.start))),
        );
      }
      final valid = Chord.parse(match[1]!) != null;
      spans.add(
        TextSpan(
          text: readableNotes(match[0]!),
          style: style?.copyWith(
            color: valid ? colors.primary : colors.error,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: readableNotes(text.substring(cursor))));
    }
    return TextSpan(style: style, children: spans);
  }
}

class Editor extends StatefulWidget {
  final Song song;
  final String id, status;
  final bool paste;
  final Track? original;
  const Editor(
    this.song,
    this.id,
    this.status, {
    super.key,
    this.paste = false,
    this.original,
  });
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorSnapshot {
  final TextEditingValue value;
  final List<ChordAnchor> anchors;
  _EditorSnapshot(this.value, this.anchors);
}

class _EditorState extends State<Editor> {
  late final title = TextEditingController(text: widget.song.title);
  late final chordLayer = ChordLayerDocument.fromInline(widget.song.body);
  late final body = TextEditingController(text: chordLayer.lyrics);
  late final memo = TextEditingController(text: widget.song.memo);
  late final bpm = TextEditingController(text: widget.song.bpm?.toString() ?? '');
  final key = GlobalKey<FormState>();
  Timer? timer;
  bool dirty = false, failed = false, leaving = false;
  int? selectedKeyRoot;
  MusicalMode? selectedKeyMode;
  String? selectedGenre;
  Map<String, dynamic>? _segments;
  List<KeyCandidate> get keySuggestions =>
      MusicalKeyDetector.detectChords(value.chords);
  Song get value => Song(
    title.text,
    chordLayer.toInline(body.text),
    memo.text,
    shift: widget.song.shift,
    bpm: bpm.text.trim().isEmpty
        ? null
        : int.tryParse(bpm.text.trim()) ?? widget.song.bpm,
    meterNumerator: widget.song.meterNumerator,
    meterDenominator: widget.song.meterDenominator,
    rhythmType: widget.song.rhythmType,
    keyRoot: selectedKeyRoot,
    keyMode: selectedKeyMode,
    genre: selectedGenre,
    rhythmPattern: [...widget.song.rhythmPattern],
    sectionRhythms: Map<String, dynamic>.from(widget.song.sectionRhythms),
    segments: _segments,
  );
  final focus = FocusNode();
  bool showChords = true;
  final undo = <_EditorSnapshot>[], redo = <_EditorSnapshot>[];
  late TextEditingValue previous = body.value;
  late List<ChordAnchor> previousChords = chordLayer.copyAnchors();
  bool replay = false;

  @override
  void initState() {
    super.initState();
    selectedKeyRoot = widget.song.keyRoot;
    selectedKeyMode = widget.song.keyMode;
    selectedGenre = widget.song.genre;
    _segments = widget.song.segments == null
        ? null
        : cloneSegments(widget.song.segments!);
    previous = body.value;
    previousChords = chordLayer.copyAnchors();
    body.addListener(() {
      if (previous.text != body.text && !replay) {
        undo.add(_EditorSnapshot(previous, previousChords));
        if (undo.length > 60) undo.removeAt(0);
        redo.clear();
        chordLayer.applyTextEdit(previous.text, body.text);
      }
      previous = body.value;
      previousChords = chordLayer.copyAnchors();
    });
  }

  Future<void> openSegments() async {
    final source = value;
    if (!source.usesSegments) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Увімкнути повторювані частини?'),
          content: const Text(
            'Це необов’язковий режим для композицій зі спільними куплетами або приспівами. '
            'Звичайний текст буде перетворено на структуру, а повністю однакові блоки '
            'можуть стати спільними повторами. У цьому режимі звичайне редагування тексту '
            'та його undo/redo недоступні. Повернутися до тексту можна, але зв’язки повторів '
            'будуть втрачені. Для простого збереження або виконання пісні це не потрібно.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Не зараз'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Продовжити'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      source.enableSegments();
    }
    final updated = await Navigator.push<Song>(
      context,
      MaterialPageRoute(builder: (_) => SongSegmentsEditor(song: source)),
    );
    if (!mounted || updated == null) return;
    setState(() {
      _segments = cloneSegments(updated.segments!);
      replay = true;
      final parsed = ChordLayerDocument.fromInline(updated.body);
      chordLayer.restoreAnchors(parsed.anchors);
      body.text = parsed.lyrics;
      replay = false;
      previous = body.value;
      previousChords = chordLayer.copyAnchors();
      dirty = true;
    });
    change();
  }

  Future<void> flattenSegments() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Повернути звичайний текст?'),
        content: const Text(
          'Усі повтори залишаться в пісні як звичайний текст. Зв’язок між спільними частинами буде розірвано.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Залишити сегменти'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Перетворити на текст'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    final flattened = value.renderedBody;
    setState(() {
      _segments = null;
      replay = true;
      final parsed = ChordLayerDocument.fromInline(flattened);
      chordLayer.restoreAnchors(parsed.anchors);
      body.text = parsed.lyrics;
      replay = false;
      previous = body.value;
      previousChords = chordLayer.copyAnchors();
    });
    change();
  }

  void recordUndo() {
    undo.add(_EditorSnapshot(body.value, chordLayer.copyAnchors()));
    if (undo.length > 60) undo.removeAt(0);
    redo.clear();
  }

  void history(bool back) {
    final source = back ? undo : redo;
    if (source.isEmpty) return;
    (back ? redo : undo).add(_EditorSnapshot(body.value, chordLayer.copyAnchors()));
    final snapshot = source.removeLast();
    replay = true;
    chordLayer.restoreAnchors(snapshot.anchors);
    body.value = snapshot.value;
    replay = false;
    previous = body.value;
    previousChords = chordLayer.copyAnchors();
    change();
  }

  int get cursor =>
      body.selection.isValid ? body.selection.start : body.text.length;
  void replace(int start, int end, String text) {
    body.value = TextEditingValue(
      text: body.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    change();
  }

  void whole(String text) => replace(0, body.text.length, text);

  void setInlineScore(String source) {
    recordUndo();
    final before = body.text;
    final parsed = ChordLayerDocument.fromInline(source);
    final merged = ChordLayerDocument.fromInline(before)
      ..restoreAnchors(chordLayer.copyAnchors())
      ..applyTextEdit(before, parsed.lyrics);
    for (final anchor in parsed.anchors) {
      if (!merged.anchors.any(
        (existing) =>
            existing.offset == anchor.offset && existing.chord == anchor.chord,
      )) {
        merged.add(anchor.offset, anchor.chord);
      }
    }
    replay = true;
    chordLayer.restoreAnchors(merged.anchors);
    body.text = parsed.lyrics;
    replay = false;
    previous = body.value;
    previousChords = chordLayer.copyAnchors();
    change();
  }
  void insertLine(String line) {
    final offset = cursor;
    final start = offset == 0 ? 0 : body.text.lastIndexOf('\n', offset - 1) + 1;
    replace(start, start, '$line\n');
  }

  Future<void> chooseChord(int start, {ChordAnchor? target}) async {
    String root = 'Am', kind = '', bass = '';
    final parsed = Chord.parse(target?.chord ?? root) ?? Chord.parse('Am')!;
    final parts = parsed.label.split('/');
    root = parts.first.substring(0, parts.first.length - parsed.kind.length);
    kind = parsed.kind;
    if (parts.length > 1) bass = parts.last;
    const pitches = [
      'C',
      'C#',
      'Db',
      'D',
      'D#',
      'Eb',
      'E',
      'F',
      'F#',
      'Gb',
      'G',
      'G#',
      'Ab',
      'A',
      'A#',
      'Bb',
      'B',
    ];
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final chord = '$root$kind${bass.isEmpty ? '' : '/$bass'}';
          Widget choices(
            Iterable<String> list,
            String current,
            ValueChanged<String> select,
            String empty,
          ) => Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final v in list)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text(v.isEmpty ? empty : v),
                  selected: v == current,
                  onSelected: (_) => update(() => select(v)),
                ),
            ],
          );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          chord,
                          style: Theme.of(ctx).textTheme.headlineMedium,
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  choices(pitches, root, (v) => root = v, ''),
                  const Divider(height: 22),
                  choices(intervals.keys, kind, (v) => kind = v, 'Мажор'),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(bass.isEmpty ? 'Басова нота' : 'Бас · $bass'),
                    children: [
                      choices(['', ...pitches], bass, (v) => bass = v, 'Авто'),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.check),
                        onPressed: () => Navigator.pop(ctx, '[$chord]'),
                        label: Text(
                          target == null
                              ? 'Вставити $chord'
                              : 'Замінити на $chord',
                        ),
                      ),
                      if (target != null)
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, ''),
                          child: const Text('Прибрати акорд'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && result != null) {
      recordUndo();
      if (result.isEmpty) {
        if (target != null) chordLayer.remove(target);
      } else {
        final chord = result.substring(1, result.length - 1);
        if (target == null) {
          chordLayer.add(start, chord);
        } else {
          chordLayer.update(target, chord);
        }
      }
      change();
    }
  }

  void editAtCursor() {
    final at = cursor;
    ChordAnchor? existing;
    for (final anchor in chordLayer.anchors) {
      if (anchor.offset == at) {
        existing = anchor;
        break;
      }
    }
    chooseChord(at, target: existing);
  }

  Future<void> sections() async {
    const titles = [
      'Вступ',
      'Куплет',
      'Приспів',
      'Брідж',
      'Програш',
      'Соло',
      'Фінал',
    ];
    final i = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ActionList('Додати частину', [
        for (int j = 0; j < titles.length; j++)
          (id: j, icon: Icons.queue_music, label: titles[j]),
      ]),
    );
    if (mounted && i != null) insertLine('# ${titles[i]}');
  }

  Future<void> pattern() async {
    final steps = <String>[];
    int fret = -1;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => LunaDialog(
          title: const Text('Перебір або бій'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Обери струни від 6 до 1 або напрямок удару. Це позначка для репетиції без озвучення.',
              ),
              DropdownButton<int>(
                isExpanded: true,
                value: fret,
                items: [
                  for (int n = -1; n <= 15; n++)
                    DropdownMenuItem(
                      value: n,
                      child: Text(n < 0 ? 'Струни акорду' : 'Лад $n'),
                    ),
                ],
                onChanged: (v) => update(() => fret = v!),
              ),
              const SizedBox(height: 10),
              Text(
                steps.isEmpty ? '…' : steps.join(' · '),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              Wrap(
                spacing: 5,
                children: [
                  for (final step in [
                    '6',
                    '5',
                    '4',
                    '3',
                    '2',
                    '1',
                    'Вниз',
                    'Вгору',
                    '×',
                    '–',
                  ])
                    ActionChip(
                      label: Text(step),
                      onPressed: () => update(() {
                        final string = int.tryParse(step);
                        steps.add(
                          string == null || fret < 0
                              ? step
                              : '$string:$fret (${notes[(tuning[6 - string] + fret) % 12]})',
                        );
                      }),
                    ),
                  IconButton(
                    icon: const Icon(Icons.backspace_outlined),
                    onPressed: steps.isEmpty
                        ? null
                        : () => update(() => steps.removeLast()),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Назад'),
            ),
            FilledButton(
              onPressed: steps.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, steps.join(' · ')),
              child: const Text('Вставити'),
            ),
          ],
        ),
      ),
    );
    if (mounted && value != null) insertLine('Ритм · $value');
  }

  Widget visual() {
    final lines = body.text.split('\n');
    var lineOffset = 0;
    final rows = <Widget>[];
    for (final line in lines) {
      final offset = lineOffset;
      lineOffset += line.length + 1;
      if (line.trim().isEmpty) {
        rows.add(const SizedBox(height: 12));
        continue;
      }
      if (RegExp(r'^ *#+ *.+$').hasMatch(line)) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(
            line.replaceFirst(RegExp(r'^ *#+ *'), ''),
            style: TextStyle(color: context.sea, fontWeight: FontWeight.bold),
          ),
        ));
        continue;
      }
      if (capoLine.hasMatch(line)) {
        rows.add(Text('Капо · ' + capoOf(line).toString()));
        continue;
      }
      final words = RegExp(r'\S+').allMatches(line).toList();
      final lineAnchors = chordLayer.anchors
          .where((a) => a.offset >= offset && a.offset <= offset + line.length)
          .toList();
      final assigned = <ChordAnchor>{};
      final wordWidgets = <Widget>[];
      for (var i = 0; i < words.length; i++) {
        final word = words[i];
        final lower = i == 0 ? 0 : words[i - 1].end;
        final upper = word.end;
        final anchors = lineAnchors.where((a) =>
          !assigned.contains(a) &&
          a.offset >= offset + lower &&
          (i == words.length - 1 ? a.offset <= offset + upper : a.offset < offset + upper)
        ).toList();
        assigned.addAll(anchors);
        wordWidgets.add(DragTarget<ChordAnchor>(
          onAcceptWithDetails: (details) {
            recordUndo();
            chordLayer.move(details.data, offset + word.start);
            change();
          },
          builder: (ctx, candidates, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showChords && anchors.isNotEmpty)
                Wrap(
                  spacing: 3,
                  runSpacing: 2,
                  children: [
                    for (final anchor in anchors)
                      LongPressDraggable<ChordAnchor>(
                        data: anchor,
                        feedback: Material(
                          color: Colors.transparent,
                          child: Chip(label: Text(anchor.chord)),
                        ),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          label: Text(readableNotes(anchor.chord)),
                          onPressed: () => chooseChord(anchor.offset, target: anchor),
                        ),
                      ),
                  ],
                ),
              InkWell(
                onTap: () => chooseChord(offset + word.start),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    word[0]! + ' ',
                    style: TextStyle(
                      fontSize: 17,
                      color: candidates.isEmpty ? null : ctx.sea,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ));
      }
      final remaining = lineAnchors.where((a) => !assigned.contains(a));
      if (showChords && remaining.isNotEmpty && wordWidgets.isNotEmpty) {
        wordWidgets.add(Wrap(children: [
          for (final anchor in remaining)
            ActionChip(
              visualDensity: VisualDensity.compact,
              label: Text(readableNotes(anchor.chord)),
              onPressed: () => chooseChord(anchor.offset, target: anchor),
            ),
        ]));
      }
      rows.add(Wrap(spacing: 2, runSpacing: 8, children: wordWidgets));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }
  void change() {
    previous = body.value;
    previousChords = chordLayer.copyAnchors();
    if (mounted) setState(() => dirty = true);
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), draft);
  }

  Future<bool> draft([Song? snapshot]) async {
    try {
      libraryData.drafts[widget.id] = snapshot ?? value;
      await commit();
      return true;
    } catch (_) {
      if (mounted) setState(() => failed = true);
      return false;
    }
  }

  Future<void> leave(bool save) async {
    if (leaving) return;
    try {
      if (save && !(key.currentState?.validate() ?? false)) return;
      leaving = true;
      Song? result;
      if (save) {
        final candidate = value..title = title.text.trim();
        result = candidate;
        final same = libraryData.match(candidate, except: widget.original);
        if (same != null) {
          leaving = false;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                same.trash
                    ? 'Точна копія в кошику. Її можна відновити.'
                    : 'Така пісня вже є. Зміни назву або текст.',
              ),
            ),
          );
          return;
        }
        if (libraryData.tracks.any(
              (track) =>
                  track != widget.original &&
                  track.song.title.trim().toLowerCase() ==
                      candidate.title.toLowerCase(),
            ) &&
            widget.original?.song.title != candidate.title) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => LunaDialog(
              title: const Text('Назва вже існує'),
              content: const Text(
                'Вміст відрізняється. Зберегти як окрему версію?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Назад'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Зберегти окремо'),
                ),
              ],
            ),
          );
          if (ok != true || !mounted) {
            leaving = false;
            return;
          }
        }
      }
      if (!save && dirty) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => LunaDialog(
            title: const Text('Залишити чернетку?'),
            content: const Text(
              'Текст залишиться на пристрої до наступного відкриття.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Назад'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Відхилити'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Залишити'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (ok == null) {
          leaving = false;
          return;
        }
        timer?.cancel();
        if (ok) {
          if (!await draft()) {
            leaving = false;
            return;
          }
        } else {
          libraryData.drafts.remove(widget.id);
          await commit();
        }
      }
      timer?.cancel();
      if (save && !await draft(result)) {
        leaving = false;
        return;
      }
      if (mounted) Navigator.pop(context, result);
    } catch (exception) {
      leaving = false;
      if (mounted) {
        setState(() => failed = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не вдалося зберегти пісню: $exception')),
        );
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    focus.dispose();
    title.dispose();
    body.dispose();
    memo.dispose();
    bpm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) leave(false);
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text(
          'Редактор',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(44, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: () => leave(true),
            child: const Text('Зберегти'),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Form(
            key: key,
            onChanged: change,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    failed
                        ? 'Не вдалося зберегти. Скопіюй текст перед виходом.'
                        : dirty
                        ? 'Чернетка · лише на пристрої'
                        : widget.status,
                    style: TextStyle(
                      color: failed ? context.colors.error : context.soft,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: title,
                    validator: (s) => s!.trim().isEmpty ? 'Додай назву' : null,
                    decoration: const InputDecoration(labelText: 'Назва пісні'),
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_segments == null) ...[
                        ActionChip(
                          avatar: const Icon(Icons.add),
                          label: const Text('Акорд'),
                          onPressed: editAtCursor,
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.segment),
                          label: const Text('Частина'),
                          onPressed: sections,
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.graphic_eq),
                          label: const Text('Перебір'),
                          onPressed: pattern,
                        ),
                      ],
                      IconButton(
                        tooltip: 'Скасувати зміну',
                        onPressed: undo.isEmpty || _segments != null
                            ? null
                            : () => history(true),
                        icon: const Icon(Icons.undo),
                      ),
                      IconButton(
                        tooltip: 'Повторити зміну',
                        onPressed: redo.isEmpty || _segments != null
                            ? null
                            : () => history(false),
                        icon: const Icon(Icons.redo),
                      ),
                      if (_segments == null)
                        PopupMenuButton<int>(
                          tooltip: 'Каподастр',
                          onSelected: (v) => whole(withCapo(body.text, v)),
                          itemBuilder: (_) => [
                            for (int n = 0; n <= 12; n++)
                              PopupMenuItem(
                                value: n,
                                child: Text(
                                  n == 0 ? 'Без каподастра' : 'Лад $n',
                                ),
                              ),
                          ],
                          child: Chip(
                            label: Text('Капо · ${capoOf(body.text)}'),
                            avatar: const Icon(Icons.tune),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_segments != null) ...[
                    const Text(
                      'Сегментна композиція · текст нижче формується з порядку частин. Зміни повторюваної частини застосовуються до всіх її входжень.',
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: openSegments,
                      icon: const Icon(Icons.account_tree_outlined),
                      label: const Text('Редагувати структуру та повтори'),
                    ),
                    TextButton.icon(
                      onPressed: flattenSegments,
                      icon: const Icon(Icons.subject),
                      label: const Text('Повернути звичайний текст'),
                    ),
                    SelectableText(
                      body.text.isEmpty ? 'Порожня композиція' : body.text,
                    ),
                  ] else ...[
                    TextFormField(
                      controller: body,
                      focusNode: focus,
                      autofocus: widget.paste,
                      minLines: 6,
                      maxLines: null,
                      decoration: InputDecoration(
                        labelText: widget.paste
                            ? 'Встав слова пісні'
                            : 'Текст пісні',
                        alignLabelWithHint: true,
                        hintText: 'Встав сюди слова пісні…',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: body.text.isEmpty
                          ? null
                          : () {
                              final converted = convertScore(body.text);
                              if (converted != body.text) setInlineScore(converted);
                            },
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Розпізнати акорди з тексту'),
                    ),
                    Text(
                      'Слова — це звичайний текст. Додай акорд біля курсора або торкнися слова в акордовому шарі.',
                      style: TextStyle(color: context.soft),
                    ),
                    ExpansionTile(
                      initiallyExpanded: chordLayer.anchors.isNotEmpty,
                      tilePadding: EdgeInsets.zero,
                      title: Text('Акордовий шар · ${chordLayer.anchors.length}'),
                      subtitle: const Text(
                        'Акорди прив’язані до позицій у словах і не змішуються з текстом.',
                      ),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ActionChip(
                            avatar: Icon(
                              showChords
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            label: Text(
                              showChords ? 'Сховати акорди' : 'Показати акорди',
                            ),
                            onPressed: () => setState(
                              () => showChords = !showChords,
                            ),
                          ),
                        ),
                        visual(),
                      ],
                    ),
                  ],
                  if (token
                      .allMatches(body.text)
                      .any((m) => Chord.parse(m[1]!) == null))
                    Text(
                      'Не розпізнано · ${token.allMatches(body.text).where((m) => Chord.parse(m[1]!) == null).map((m) => m[0]).toSet().join(' ')}. Залишаю як текст.',
                      style: TextStyle(color: context.colors.error),
                    ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Додатково'),
                    subtitle: const Text(
                      'Темп, жанр, тональність, нотатки та повтори — усе необов’язково.',
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: TextFormField(
                          controller: bpm,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Темп пісні · BPM',
                            helperText: 'Не знаєш темп — залиш порожнім.',
                          ),
                          validator: (raw) {
                            final value = raw?.trim() ?? '';
                            if (value.isEmpty) return null;
                            final parsed = int.tryParse(value);
                            if (parsed == null || parsed < 40 || parsed > 200) {
                              return 'Вкажи 40–200 або залиш порожнім.';
                            }
                            return null;
                          },
                        ),
                      ),
                      if (_segments == null)
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          leading: const Icon(Icons.repeat),
                          title: const Text('Повторювані частини'),
                          subtitle: const Text(
                            'Можна залишити звичайний текст — це не обов’язково.',
                          ),
                          trailing: TextButton(
                            onPressed: openSegments,
                            child: const Text('Налаштувати'),
                          ),
                        )
                      else
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          leading: const Icon(Icons.queue_music),
                          title: Text(
                            'Частини · ${_segments!['order'].length}',
                          ),
                          trailing: TextButton(
                            onPressed: openSegments,
                            child: const Text('Редагувати'),
                          ),
                        ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Жанр пісні'),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String?>(
                            key: ValueKey('song-genre-$selectedGenre'),
                            initialValue: selectedGenre,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Жанр',
                            ),
                            hint: const Text('Не задано'),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Не задано'),
                              ),
                              for (final entry in songGenreLabels.entries)
                                DropdownMenuItem<String?>(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                            ],
                            onChanged: (value) {
                              setState(() => selectedGenre = value);
                              change();
                            },
                          ),
                          const SizedBox(height: 14),
                          const Text('Тональність пісні'),
                          const SizedBox(height: 4),
                          Text(
                            selectedKeyRoot == null
                                ? 'Автоматичний контекст · тональність не зафіксована'
                                : 'Вручну задана тональність',
                            style: TextStyle(color: context.soft),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  key: ValueKey(
                                    'song-key-root-$selectedKeyRoot',
                                  ),
                                  initialValue: selectedKeyRoot ?? -1,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Тоніка',
                                  ),
                                  items: [
                                    const DropdownMenuItem(
                                      value: -1,
                                      child: Text('Автоматично'),
                                    ),
                                    for (var i = 0; i < notes.length; i++)
                                      DropdownMenuItem(
                                        value: i,
                                        child: Text(notes[i]),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    setState(() {
                                      selectedKeyRoot =
                                          value == null || value < 0
                                          ? null
                                          : value;
                                      if (selectedKeyRoot == null) {
                                        selectedKeyMode = null;
                                      } else {
                                        selectedKeyMode ??= MusicalMode.major;
                                      }
                                    });
                                    change();
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: DropdownButtonFormField<MusicalMode>(
                                  key: ValueKey(
                                    'song-key-mode-$selectedKeyMode',
                                  ),
                                  initialValue:
                                      selectedKeyMode ?? MusicalMode.major,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Лад',
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: MusicalMode.major,
                                      child: Text('Мажор'),
                                    ),
                                    DropdownMenuItem(
                                      value: MusicalMode.minor,
                                      child: Text('Мінор'),
                                    ),
                                  ],
                                  onChanged: selectedKeyRoot == null
                                      ? null
                                      : (value) {
                                          setState(
                                            () => selectedKeyMode = value,
                                          );
                                          change();
                                        },
                                ),
                              ),
                            ],
                          ),
                          if (selectedKeyRoot == null &&
                              keySuggestions.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Попередня оцінка за акордами: '
                              '${notes[keySuggestions.first.root]} '
                              '${keySuggestions.first.mode == MusicalMode.major ? 'мажор' : 'мінор'}',
                              style: TextStyle(color: context.soft),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                      const SizedBox(height: 12),
                  TextFormField(
                    controller: memo,
                    minLines: 2,
                    maxLines: null,
                    decoration: const InputDecoration(
                      labelText: 'Нотатки до пісні',
                    ),
                  ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
).hasMatch(line)) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(
            line.replaceFirst(RegExp(r'^ *#+ *'), ''),
            style: TextStyle(color: context.sea, fontWeight: FontWeight.bold),
          ),
        ));
        continue;
      }
      if (capoLine.hasMatch(line)) {
        rows.add(Text('Капо · ' + capoOf(line).toString()));
        continue;
      }
      final words = RegExp(r'\\S+').allMatches(line).toList();
      final lineAnchors = chordLayer.anchors
          .where((a) => a.offset >= offset && a.offset <= offset + line.length)
          .toList();
      final assigned = <ChordAnchor>{};
      final wordWidgets = <Widget>[];
      for (var i = 0; i < words.length; i++) {
        final word = words[i];
        final lower = i == 0 ? 0 : words[i - 1].end;
        final upper = word.end;
        final anchors = lineAnchors.where((a) =>
          !assigned.contains(a) &&
          a.offset >= offset + lower &&
          (i == words.length - 1 ? a.offset <= offset + upper : a.offset < offset + upper)
        ).toList();
        assigned.addAll(anchors);
        wordWidgets.add(DragTarget<ChordAnchor>(
          onAcceptWithDetails: (details) {
            recordUndo();
            chordLayer.move(details.data, offset + word.start);
            change();
          },
          builder: (ctx, candidates, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showChords && anchors.isNotEmpty)
                Wrap(
                  spacing: 3,
                  runSpacing: 2,
                  children: [
                    for (final anchor in anchors)
                      LongPressDraggable<ChordAnchor>(
                        data: anchor,
                        feedback: Material(
                          color: Colors.transparent,
                          child: Chip(label: Text(anchor.chord)),
                        ),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          label: Text(readableNotes(anchor.chord)),
                          onPressed: () => chooseChord(anchor.offset, target: anchor),
                        ),
                      ),
                  ],
                ),
              InkWell(
                onTap: () => chooseChord(offset + word.start),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    word[0]! + ' ',
                    style: TextStyle(
                      fontSize: 17,
                      color: candidates.isEmpty ? null : ctx.sea,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ));
      }
      final remaining = lineAnchors.where((a) => !assigned.contains(a));
      if (showChords && remaining.isNotEmpty && wordWidgets.isNotEmpty) {
        wordWidgets.add(Wrap(children: [
          for (final anchor in remaining)
            ActionChip(
              visualDensity: VisualDensity.compact,
              label: Text(readableNotes(anchor.chord)),
              onPressed: () => chooseChord(anchor.offset, target: anchor),
            ),
        ]));
      }
      rows.add(Wrap(spacing: 2, runSpacing: 8, children: wordWidgets));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }
  void change() {
    if (mounted) setState(() => dirty = true);
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), draft);
  }

  Future<bool> draft([Song? snapshot]) async {
    try {
      libraryData.drafts[widget.id] = snapshot ?? value;
      await commit();
      return true;
    } catch (_) {
      if (mounted) setState(() => failed = true);
      return false;
    }
  }

  Future<void> leave(bool save) async {
    if (leaving) return;
    try {
      if (save && !(key.currentState?.validate() ?? false)) return;
      leaving = true;
      Song? result;
      if (save) {
        final candidate = value..title = title.text.trim();
        result = candidate;
        final same = libraryData.match(candidate, except: widget.original);
        if (same != null) {
          leaving = false;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                same.trash
                    ? 'Точна копія в кошику. Її можна відновити.'
                    : 'Така пісня вже є. Зміни назву або текст.',
              ),
            ),
          );
          return;
        }
        if (libraryData.tracks.any(
              (track) =>
                  track != widget.original &&
                  track.song.title.trim().toLowerCase() ==
                      candidate.title.toLowerCase(),
            ) &&
            widget.original?.song.title != candidate.title) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => LunaDialog(
              title: const Text('Назва вже існує'),
              content: const Text(
                'Вміст відрізняється. Зберегти як окрему версію?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Назад'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Зберегти окремо'),
                ),
              ],
            ),
          );
          if (ok != true || !mounted) {
            leaving = false;
            return;
          }
        }
      }
      if (!save && dirty) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => LunaDialog(
            title: const Text('Залишити чернетку?'),
            content: const Text(
              'Текст залишиться на пристрої до наступного відкриття.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Назад'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Відхилити'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Залишити'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (ok == null) {
          leaving = false;
          return;
        }
        timer?.cancel();
        if (ok) {
          if (!await draft()) {
            leaving = false;
            return;
          }
        } else {
          libraryData.drafts.remove(widget.id);
          await commit();
        }
      }
      timer?.cancel();
      if (save && !await draft(result)) {
        leaving = false;
        return;
      }
      if (mounted) Navigator.pop(context, result);
    } catch (exception) {
      leaving = false;
      if (mounted) {
        setState(() => failed = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не вдалося зберегти пісню: $exception')),
        );
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    focus.dispose();
    title.dispose();
    body.dispose();
    memo.dispose();
    bpm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) leave(false);
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text(
          'Редактор',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(44, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: () => leave(true),
            child: const Text('Зберегти'),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Form(
            key: key,
            onChanged: change,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    failed
                        ? 'Не вдалося зберегти. Скопіюй текст перед виходом.'
                        : dirty
                        ? 'Чернетка · лише на пристрої'
                        : widget.status,
                    style: TextStyle(
                      color: failed ? context.colors.error : context.soft,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: title,
                    validator: (s) => s!.trim().isEmpty ? 'Додай назву' : null,
                    decoration: const InputDecoration(labelText: 'Назва пісні'),
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_segments == null) ...[
                        ActionChip(
                          avatar: const Icon(Icons.add),
                          label: const Text('Акорд'),
                          onPressed: editAtCursor,
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.segment),
                          label: const Text('Частина'),
                          onPressed: sections,
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.graphic_eq),
                          label: const Text('Перебір'),
                          onPressed: pattern,
                        ),
                      ],
                      IconButton(
                        tooltip: 'Скасувати зміну тексту',
                        onPressed: undo.isEmpty || _segments != null
                            ? null
                            : () => history(true),
                        icon: const Icon(Icons.undo),
                      ),
                      IconButton(
                        tooltip: 'Повторити зміну тексту',
                        onPressed: redo.isEmpty || _segments != null
                            ? null
                            : () => history(false),
                        icon: const Icon(Icons.redo),
                      ),
                      if (_segments == null)
                        PopupMenuButton<int>(
                          tooltip: 'Каподастр',
                          onSelected: (v) => whole(withCapo(body.text, v)),
                          itemBuilder: (_) => [
                            for (int n = 0; n <= 12; n++)
                              PopupMenuItem(
                                value: n,
                                child: Text(
                                  n == 0 ? 'Без каподастра' : 'Лад $n',
                                ),
                              ),
                          ],
                          child: Chip(
                            label: Text('Капо · ${capoOf(body.text)}'),
                            avatar: const Icon(Icons.tune),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_segments != null) ...[
                    const Text(
                      'Сегментна композиція · текст нижче формується з порядку частин. Зміни повторюваної частини застосовуються до всіх її входжень.',
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: openSegments,
                      icon: const Icon(Icons.account_tree_outlined),
                      label: const Text('Редагувати структуру та повтори'),
                    ),
                    TextButton.icon(
                      onPressed: flattenSegments,
                      icon: const Icon(Icons.subject),
                      label: const Text('Повернути звичайний текст'),
                    ),
                    SelectableText(
                      body.text.isEmpty ? 'Порожня композиція' : body.text,
                    ),
                  ] else ...[
                    TextFormField(
                      controller: body,
                      focusNode: focus,
                      autofocus: widget.paste,
                      minLines: 6,
                      maxLines: null,
                      decoration: InputDecoration(
                        labelText: widget.paste
                            ? 'Встав текст пісні'
                            : 'Текст пісні',
                        alignLabelWithHint: true,
                        hintText: 'Куплет або рядки з акордами…',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: body.text.isEmpty
                          ? null
                          : () {
                              final next = convertScore(body.text);
                              if (next != body.text) whole(next);
                            },
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Розпізнати акорди'),
                    ),
                    Text(
                      'Постав курсор перед складом і натисни «Акорд». Рядки типу Am, C, F, E можна розпізнати автоматично.',
                      style: TextStyle(color: context.soft),
                    ),
                    if (token.hasMatch(body.text))
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Візуальне розташування акордів'),
                        subtitle: const Text(
                          'Додатковий перегляд — текст вище залишається основним редактором.',
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: ActionChip(
                              avatar: Icon(
                                showChords
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              label: Text(
                                showChords
                                    ? 'Сховати акорди'
                                    : 'Показати акорди',
                              ),
                              onPressed: () => setState(
                                () => showChords = !showChords,
                              ),
                            ),
                          ),
                          visual(),
                        ],
                      ),
                  ],
                  if (token
                      .allMatches(body.text)
                      .any((m) => Chord.parse(m[1]!) == null))
                    Text(
                      'Не розпізнано · ${token.allMatches(body.text).where((m) => Chord.parse(m[1]!) == null).map((m) => m[0]).toSet().join(' ')}. Залишаю як текст.',
                      style: TextStyle(color: context.colors.error),
                    ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Додатково'),
                    subtitle: const Text(
                      'Темп, жанр, тональність, нотатки та повтори — усе необов’язково.',
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: TextFormField(
                          controller: bpm,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Темп пісні · BPM',
                            helperText: 'Не знаєш темп — залиш порожнім.',
                          ),
                          validator: (raw) {
                            final value = raw?.trim() ?? '';
                            if (value.isEmpty) return null;
                            final parsed = int.tryParse(value);
                            if (parsed == null || parsed < 40 || parsed > 200) {
                              return 'Вкажи 40–200 або залиш порожнім.';
                            }
                            return null;
                          },
                        ),
                      ),
                      if (_segments == null)
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          leading: const Icon(Icons.repeat),
                          title: const Text('Повторювані частини'),
                          subtitle: const Text(
                            'Можна залишити звичайний текст — це не обов’язково.',
                          ),
                          trailing: TextButton(
                            onPressed: openSegments,
                            child: const Text('Налаштувати'),
                          ),
                        )
                      else
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          leading: const Icon(Icons.queue_music),
                          title: Text(
                            'Частини · ${_segments!['order'].length}',
                          ),
                          trailing: TextButton(
                            onPressed: openSegments,
                            child: const Text('Редагувати'),
                          ),
                        ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Жанр пісні'),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String?>(
                            key: ValueKey('song-genre-$selectedGenre'),
                            initialValue: selectedGenre,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Жанр',
                            ),
                            hint: const Text('Не задано'),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Не задано'),
                              ),
                              for (final entry in songGenreLabels.entries)
                                DropdownMenuItem<String?>(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                            ],
                            onChanged: (value) {
                              setState(() => selectedGenre = value);
                              change();
                            },
                          ),
                          const SizedBox(height: 14),
                          const Text('Тональність пісні'),
                          const SizedBox(height: 4),
                          Text(
                            selectedKeyRoot == null
                                ? 'Автоматичний контекст · тональність не зафіксована'
                                : 'Вручну задана тональність',
                            style: TextStyle(color: context.soft),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  key: ValueKey(
                                    'song-key-root-$selectedKeyRoot',
                                  ),
                                  initialValue: selectedKeyRoot ?? -1,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Тоніка',
                                  ),
                                  items: [
                                    const DropdownMenuItem(
                                      value: -1,
                                      child: Text('Автоматично'),
                                    ),
                                    for (var i = 0; i < notes.length; i++)
                                      DropdownMenuItem(
                                        value: i,
                                        child: Text(notes[i]),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    setState(() {
                                      selectedKeyRoot =
                                          value == null || value < 0
                                          ? null
                                          : value;
                                      if (selectedKeyRoot == null) {
                                        selectedKeyMode = null;
                                      } else {
                                        selectedKeyMode ??= MusicalMode.major;
                                      }
                                    });
                                    change();
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: DropdownButtonFormField<MusicalMode>(
                                  key: ValueKey(
                                    'song-key-mode-$selectedKeyMode',
                                  ),
                                  initialValue:
                                      selectedKeyMode ?? MusicalMode.major,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Лад',
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: MusicalMode.major,
                                      child: Text('Мажор'),
                                    ),
                                    DropdownMenuItem(
                                      value: MusicalMode.minor,
                                      child: Text('Мінор'),
                                    ),
                                  ],
                                  onChanged: selectedKeyRoot == null
                                      ? null
                                      : (value) {
                                          setState(
                                            () => selectedKeyMode = value,
                                          );
                                          change();
                                        },
                                ),
                              ),
                            ],
                          ),
                          if (selectedKeyRoot == null &&
                              keySuggestions.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Попередня оцінка за акордами: '
                              '${notes[keySuggestions.first.root]} '
                              '${keySuggestions.first.mode == MusicalMode.major ? 'мажор' : 'мінор'}',
                              style: TextStyle(color: context.soft),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                      const SizedBox(height: 12),
                  TextFormField(
                    controller: memo,
                    minLines: 2,
                    maxLines: null,
                    decoration: const InputDecoration(
                      labelText: 'Нотатки до пісні',
                    ),
                  ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
