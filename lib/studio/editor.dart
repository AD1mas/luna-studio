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
  late final generalBody = TextEditingController(
    text: chordLayer.toInline(body.text),
  );
  late final memo = TextEditingController(text: widget.song.memo);
  late final bpm = TextEditingController(text: widget.song.bpm?.toString() ?? '');
  final key = GlobalKey<FormState>();
  Timer? timer;
  bool dirty = false, failed = false, leaving = false;
  int? selectedKeyRoot;
  MusicalMode? selectedKeyMode;
  String? selectedGenre;
  Map<String, dynamic>? _segments;
  int? get automaticKeyRoot {
    for (final anchor in chordLayer.anchors) {
      final chord = Chord.parse(anchor.chord);
      if (chord != null) return chord.root;
    }
    return null;
  }
  MusicalMode? get automaticKeyMode {
    for (final anchor in chordLayer.anchors) {
      final kind = Chord.parse(anchor.chord)?.kind;
      if (kind == null) continue;
      return kind == 'm' || (kind.startsWith('m') && !kind.startsWith('maj'))
          ? MusicalMode.minor
          : MusicalMode.major;
    }
    return null;
  }
  int? get chordKeyRoot => selectedKeyRoot ?? automaticKeyRoot;
  MusicalMode get chordKeyMode =>
      selectedKeyMode ??
      (selectedKeyRoot == null ? automaticKeyMode : null) ??
      MusicalMode.major;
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
  final generalFocus = FocusNode();
  bool _syncingGeneral = false;
  final ValueNotifier<bool> _isDraggingChord = ValueNotifier(false);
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
    generalBody.addListener(() {
      if (_syncingGeneral || !generalFocus.hasFocus) return;
      final source = generalBody.text;
      if (source != chordLayer.toInline(body.text)) {
        setGeneralScore(source);
      }
    });
    body.addListener(() {
      if (previous.text != body.text && !replay) {
        undo.add(_EditorSnapshot(previous, previousChords));
        if (undo.length > 60) undo.removeAt(0);
        redo.clear();
        if (previous.selection.isValid && body.selection.isValid) {
          final start = previous.selection.start;
          final end = previous.selection.end;
          final insertedLength =
              body.text.length - (previous.text.length - (end - start));
          chordLayer.applyTextEdit(
            previous.text,
            body.text,
            replacedStart: start,
            replacedEnd: end,
            insertedLength: insertedLength,
          );
        } else {
          chordLayer.applyTextEdit(previous.text, body.text);
        }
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
      undo.clear();
      redo.clear();
      replay = true;
      final parsed = ChordLayerDocument.fromInline(updated.body);
      chordLayer.setLyrics(parsed.lyrics);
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
      undo.clear();
      redo.clear();
      replay = true;
      final parsed = ChordLayerDocument.fromInline(flattened);
      chordLayer.setLyrics(parsed.lyrics);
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
    chordLayer.setLyrics(snapshot.value.text);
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

  void setGeneralScore(String source) {
    if (source == chordLayer.toInline(body.text)) return;
    recordUndo();
    final parsed = ChordLayerDocument.fromInline(source);
    replay = true;
    chordLayer.setLyrics(parsed.lyrics);
    chordLayer.restoreAnchors(parsed.anchors);
    body.text = parsed.lyrics;
    replay = false;
    previous = body.value;
    previousChords = chordLayer.copyAnchors();
    change(forceCombinedSync: false);
  }

  void syncGeneralText({bool force = false}) {
    if (generalFocus.hasFocus && !force) return;
    final source = chordLayer.toInline(body.text);
    if (generalBody.text == source) return;
    _syncingGeneral = true;
    generalBody.value = TextEditingValue(
      text: source,
      selection: TextSelection.collapsed(offset: source.length),
    );
    _syncingGeneral = false;
  }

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
    chordLayer.setLyrics(parsed.lyrics);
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
    final hasKeyContext = chordKeyRoot != null;
    String root = hasKeyContext ? notes[chordKeyRoot!] : 'A';
    String kind = hasKeyContext
        ? chordKeyMode == MusicalMode.minor
              ? 'm'
              : ''
        : 'm';
    String bass = '';
    final parsed = Chord.parse(target?.chord ?? '$root$kind') ??
        Chord.parse('Am')!;
    final parts = parsed.label.split('/');
    root = parts.first.substring(0, parts.first.length - parsed.kind.length);
    kind = parsed.kind;
    if (parts.length > 1) bass = parts.last;

    const pitches = [
      'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B',
    ];
    final basicKinds = ['', 'm'];
    final contextRoot = chordKeyRoot;
    final contextMode = chordKeyMode;
    final scale = contextRoot == null
        ? <int>[]
        : ScaleDefinition.pitchClasses(
            contextRoot,
            contextMode == MusicalMode.minor
                ? MusicalScale.naturalMinor
                : MusicalScale.major,
          );
    const majorQualities = ['', 'm', 'm', '', '', 'm', 'dim'];
    // Use harmonic minor for the dominant: the raised leading tone makes V major.
    const minorQualities = ['m', 'dim', '', 'm', '', '', ''];
    String? diatonicQuality(String note) {
      if (scale.isEmpty) return null;
      final pitch = Chord.parse(note)?.root;
      if (pitch == null) return null;
      final degree = scale.indexOf(pitch);
      if (degree < 0) return null;
      if (contextMode == MusicalMode.minor && degree == 4) return '';
      return (contextMode == MusicalMode.minor
          ? minorQualities
          : majorQualities)[degree];
    }

    bool showAdvanced = !basicKinds.contains(kind) ||
        (scale.isNotEmpty && diatonicQuality(root) != kind);
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final chord = '$root$kind${bass.isEmpty ? '' : '/$bass'}';
          final rootChoices = showAdvanced || scale.isEmpty
              ? [...pitches, if (!pitches.contains(root)) root]
              : [
                  for (final pitch in pitches)
                    if (scale.contains(Chord.parse(pitch)!.root)) pitch,
                  if (!scale.contains(Chord.parse(root)?.root ?? -1)) root,
                ];
          final allowedKinds = showAdvanced
              ? intervals.keys.toList()
              : scale.isEmpty
                  ? basicKinds
                  : [diatonicQuality(root) ?? ''];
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
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.72,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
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
                  if (scale.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Діатонічні акорди · ${notes[contextRoot!]} '
                        '${contextMode == MusicalMode.minor ? 'мінор' : 'мажор'}'
                        '${selectedKeyRoot == null ? ' · за першим акордом' : ''}',
                        style: TextStyle(color: context.soft),
                      ),
                    ),
                  choices(
                    rootChoices,
                    root,
                    (v) => update(() {
                      root = v;
                      if (!showAdvanced) kind = diatonicQuality(v) ?? '';
                    }),
                    '',
                  ),
                  const Divider(height: 22),
                  if (!showAdvanced)
                    choices(
                      allowedKinds,
                      kind,
                      (v) => kind = v,
                      'Мажор',
                    ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    initiallyExpanded: showAdvanced,
                    onExpansionChanged: (value) => update(() {
                      showAdvanced = value;
                      if (!value) {
                        if (scale.isNotEmpty &&
                            diatonicQuality(root) == null) {
                          root = notes[contextRoot!];
                        }
                        kind = scale.isNotEmpty
                            ? diatonicQuality(root) ?? ''
                            : basicKinds.contains(kind)
                                ? kind
                                : '';
                        bass = '';
                      }
                    }),
                    title: const Text('Інші акорди й бас'),
                    subtitle: const Text(
                      'Септакорди, sus, dim, add9 та інші варіанти',
                    ),
                    children: [
                      choices(
                        intervals.keys,
                        kind,
                        (v) => kind = v,
                        'Мажор',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        bass.isEmpty ? 'Басова нота · автоматично' : 'Бас · $bass',
                        style: Theme.of(ctx).textTheme.labelLarge,
                      ),
                      choices(
                        ['', ...pitches],
                        bass,
                        (v) => bass = v,
                        'Авто',
                      ),
                    ],
                  ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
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

  Widget _draggableChord(ChordAnchor anchor) => LongPressDraggable<ChordAnchor>(
    data: anchor,
    onDragStarted: () => _isDraggingChord.value = true,
    onDragEnd: (_) => _isDraggingChord.value = false,
    feedback: Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.shadow.withValues(alpha: .14),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
            readableNotes(anchor.chord),
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      ),
    ),
    child: ActionChip(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      label: Text(readableNotes(anchor.chord)),
      onPressed: () => chooseChord(anchor.offset, target: anchor),
    ),
  );

  Widget visual() {
    final lines = body.text.split('\n');
    final textScaler = MediaQuery.textScalerOf(context);
    final lyricStyle = DefaultTextStyle.of(context).style.merge(
      TextStyle(
        fontSize: 17,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
    final chordStyle = Theme.of(context).chipTheme.labelStyle ??
        Theme.of(context).textTheme.labelLarge ??
        const TextStyle(fontSize: 14);
    var lineOffset = 0;
    final rows = <Widget>[];

    for (final line in lines) {
      final offset = lineOffset;
      lineOffset += line.length + 1;
      final lineAnchors = chordLayer.anchors
          .where((a) => a.offset >= offset && a.offset <= offset + line.length)
          .toList();

      if (line.trim().isEmpty) {
        rows.add(
          lineAnchors.isNotEmpty
              ? Wrap(
                  spacing: 4,
                  children: [
                    for (final anchor in lineAnchors) _draggableChord(anchor),
                  ],
                )
              : const SizedBox(height: 12),
        );
        continue;
      }
      if (RegExp(r'^ *#+ *.+$').hasMatch(line)) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(
            line.replaceFirst(RegExp(r'^ *#+ *'), ''),
            style: TextStyle(color: context.sea, fontWeight: FontWeight.bold),
            softWrap: false,
            maxLines: 1,
          ),
        ));
        continue;
      }
      if (capoLine.hasMatch(line)) {
        rows.add(Text('Капо · ' + capoOf(line).toString()));
        continue;
      }

      // Keep each lyric line on one horizontal track. TextPainter must use
      // the same TextScaler as Text, otherwise large accessibility fonts can
      // make the measured slots narrower than the rendered words.
      final words = RegExp(r'\S+').allMatches(line).toList();
      final assigned = <ChordAnchor>{};
      final anchorsByWord = <List<ChordAnchor>>[];
      final wordWidths = <double>[];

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
        anchorsByWord.add(anchors);

        final painter = TextPainter(
          text: TextSpan(text: word[0]!, style: lyricStyle),
          textScaler: textScaler,
          textDirection: Directionality.of(context),
        )..layout();
        var slotWidth = painter.width + 2;

        if (anchors.isNotEmpty) {
          var chordsWidth = 0.0;
          for (final anchor in anchors) {
            final chordPainter = TextPainter(
              text: TextSpan(
                text: readableNotes(anchor.chord),
                style: chordStyle,
              ),
              textScaler: textScaler,
              textDirection: Directionality.of(context),
            )..layout();
            chordsWidth += chordPainter.width + 26;
          }
          if (chordsWidth > slotWidth) slotWidth = chordsWidth;
        }
        wordWidths.add(slotWidth);
      }

      final remaining = lineAnchors.where((a) => !assigned.contains(a)).toList();
      // Keep each chord lane attached to its lyric word. Wrap lets long
      // lines flow onto another row, so drop targets stay inside the viewport.
      rows.add(
        Wrap(
          alignment: WrapAlignment.start,
          spacing: 8,
          runSpacing: 0,
          children: [
            for (var i = 0; i < words.length; i++)
              SizedBox(
                width: wordWidths[i],
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                      SizedBox(
                        height: 36,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: anchorsByWord[i].isEmpty
                              ? const SizedBox.shrink()
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (var j = 0; j < anchorsByWord[i].length; j++) ...[
                                      if (j > 0) const SizedBox(width: 3),
                                      _draggableChord(anchorsByWord[i][j]),
                                    ],
                                  ],
                                ),
                        ),
                      ),
                    DragTarget<ChordAnchor>(
                      onWillAcceptWithDetails: (_) => true,
                      onAcceptWithDetails: (details) {
                        recordUndo();
                        chordLayer.move(details.data, offset + words[i].start);
                        change();
                      },
                      builder: (ctx, candidates, _) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => chooseChord(offset + words[i].start),
                        child: Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(minHeight: 34),
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          decoration: BoxDecoration(
                            color: candidates.isEmpty
                                ? Colors.transparent
                                : ctx.sea.withValues(alpha: .13),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            words[i][0]!,
                            style: lyricStyle.copyWith(
                              color: candidates.isEmpty ? null : ctx.sea,
                              decoration: TextDecoration.none,
                            ),
                            textScaler: textScaler,
                            softWrap: false,
                            maxLines: 1,
                            overflow: TextOverflow.visible,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (remaining.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Wrap(
                  spacing: 3,
                  children: [
                    for (final anchor in remaining) _draggableChord(anchor),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  void change({bool forceCombinedSync = true}) {
    if (leaving) return;
    previous = body.value;
    previousChords = chordLayer.copyAnchors();
    syncGeneralText(force: forceCombinedSync);
    if (mounted) setState(() => dirty = true);
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), draft);
  }

  Future<bool> draft({Song? snapshot, bool allowLeaving = false}) async {
    if (leaving && !allowLeaving) return true;
    try {
      libraryData.draftTrash.remove(widget.id);
      libraryData.drafts[widget.id] = snapshot ?? value;
      await commit();
      return true;
    } catch (_) {
      if (mounted) setState(() => failed = true);
      return false;
    }
  }

  void _setLeaving(bool value) {
    if (leaving == value) return;
    if (mounted) {
      setState(() => leaving = value);
    } else {
      leaving = value;
    }
  }

  void _resumeDraftAutosave() {
    if (!mounted || !dirty) return;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), draft);
  }

  Future<void> leave(bool save) async {
    if (leaving) return;
    try {
      _setLeaving(true);
      var shouldSave = save;
      Song? result;

      if (!shouldSave && dirty) {
        final choice = await showDialog<bool>(
          context: context,
          builder: (ctx) => LunaDialog(
            title: const Text('Зберегти зміни?'),
            content: const Text(
              'Зміни буде записано в цю пісню, без створення окремої чернетки.',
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
                child: const Text('Зберегти'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (choice == null) {
          _setLeaving(false);
          _resumeDraftAutosave();
          return;
        }
        shouldSave = choice;
      }

      timer?.cancel();
      if (shouldSave) {
        if (!(key.currentState?.validate() ?? false)) {
          _setLeaving(false);
          _resumeDraftAutosave();
          return;
        }
        final candidate = value..title = title.text.trim();
        result = candidate;
        final same = libraryData.match(candidate, except: widget.original);
        if (same != null) {
          _setLeaving(false);
          _resumeDraftAutosave();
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
            _setLeaving(false);
            _resumeDraftAutosave();
            return;
          }
        }
        if (!await draft(snapshot: result, allowLeaving: true)) {
          _setLeaving(false);
          return;
        }
      } else if (dirty) {
        libraryData.discardDraft(widget.id, snapshot: value);
        await commit();
      }

      if (mounted) Navigator.pop(context, result);
    } catch (exception) {
      _setLeaving(false);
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
    generalFocus.dispose();
    _isDraggingChord.dispose();
    title.dispose();
    body.dispose();
    generalBody.dispose();
    memo.dispose();
    bpm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Allow leave() to complete its explicit save/discard navigation.
    canPop: !dirty || leaving,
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
      body: Stack(
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Form(
            key: key,
            onChanged: () => change(forceCombinedSync: false),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        failed
                            ? 'Не вдалося зберегти. Скопіюй текст перед виходом.'
                            : dirty
                            ? 'Чернетка · лише на пристрої'
                            : widget.status,
                        style: TextStyle(
                          color: failed ? context.colors.error : context.soft,
                        ),
                      ),
                    ),
                  ),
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
                    ExpansionTile(
                      initiallyExpanded: false,
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Текст пісні'),
                      subtitle: const Text('Слова пісні без позначень акордів.'),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      children: [
                        TextFormField(
                          key: const ValueKey('song-lyrics-editor'),
                          controller: body,
                          focusNode: focus,
                          autofocus: widget.paste,
                          spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                          autocorrect: false,
                          enableSuggestions: false,
                          minLines: 6,
                          maxLines: null,
                          decoration: InputDecoration(
                            alignLabelWithHint: true,
                            hintText: widget.paste
                                ? 'Встав слова пісні…'
                                : 'Встав або відредагуй слова…',
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: body.text.isEmpty
                                ? null
                                : () {
                                    final converted = convertScore(body.text);
                                    final hasInlineChords = token.allMatches(body.text).any(
                                      (match) => Chord.parse(match[1]!) != null,
                                    );
                                    if (converted != body.text || hasInlineChords) {
                                      setInlineScore(converted);
                                    }
                                  },
                            icon: const Icon(Icons.auto_awesome, size: 18),
                            label: const Text('Розпізнати акорди'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ExpansionTile(
                      initiallyExpanded: false,
                      tilePadding: EdgeInsets.zero,
                      title: Text('Акордовий шар · ${chordLayer.anchors.length}'),
                      subtitle: const Text(
                        'Акорди розташовані над словами й прив’язані до них.',
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      children: [
                        visual(),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (token
                      .allMatches(body.text)
                      .any((m) => Chord.parse(m[1]!) == null))
                    Text(
                      'Не розпізнано · ${token.allMatches(body.text).where((m) => Chord.parse(m[1]!) == null).map((m) => m[0]).toSet().join(' ')}. Залишаю як текст.',
                      style: TextStyle(color: context.colors.error),
                    ),
                  ExpansionTile(
                    initiallyExpanded: false,
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Загальний текст'),
                    subtitle: const Text(
                      'Слова й акорди разом · формат [Am]Слова [C]далі.',
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                    children: [
                      TextFormField(
                        key: const ValueKey('song-combined-editor'),
                        controller: generalBody,
                        focusNode: generalFocus,
                        spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                        minLines: 6,
                        maxLines: null,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          alignLabelWithHint: true,
                          hintText: '[Am]Слова [C]далі…',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ExpansionTile(
                    initiallyExpanded: false,
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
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
                                ? automaticKeyRoot == null
                                    ? 'Автоматично · очікує першого акорду'
                                    : 'Автоматично · за першим акордом: ${notes[automaticKeyRoot!]} ${automaticKeyMode == MusicalMode.minor ? 'мінор' : 'мажор'}'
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
                        ],
                      ),
                    ),
                  ),

                      const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
                    child: TextFormField(
                      controller: memo,
                      minLines: 3,
                      maxLines: null,
                      decoration: const InputDecoration(
                        labelText: 'Нотатки до пісні',
                        alignLabelWithHint: true,
                        hintText: 'Ідеї, настрій або деталі виконання…',
                      ),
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
          ValueListenableBuilder<bool>(
            valueListenable: _isDraggingChord,
            builder: (context, isDragging, _) {
              if (!isDragging) return const SizedBox.shrink();
              return Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Center(
                  child: DragTarget<ChordAnchor>(
                    onWillAcceptWithDetails: (_) => true,
                    onAcceptWithDetails: (details) {
                      recordUndo();
                      chordLayer.remove(details.data);
                      _isDraggingChord.value = false;
                      change();
                    },
                    builder: (context, candidates, _) {
                      final colors = Theme.of(context).colorScheme;
                      final active = candidates.isNotEmpty;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        height: 44,
                        constraints: const BoxConstraints(maxWidth: 260),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: active
                              ? colors.error.withValues(alpha: .14)
                              : colors.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: colors.error.withValues(alpha: active ? .72 : .42),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.delete_outline, size: 18, color: colors.error),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                active ? 'Відпусти для видалення' : 'Видалити акорд',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: colors.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}
