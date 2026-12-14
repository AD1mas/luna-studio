import 'appearance.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'library.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'music.dart';
import 'score.dart';
import 'book.dart';
import 'cloud.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'art.dart';
import 'editor.dart';
import 'space.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await loadVault();
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text(
              'Не вдалося відкрити сховище Luna. Не очищай дані. Закрий інші вкладки та онови сторінку.',
            ),
          ),
        ),
      ),
    );
    return;
  }
  await readAppearance();
  runApp(
    ValueListenableBuilder<ThemeMode>(
      valueListenable: appearance,
      builder: (_, mode, child) => ValueListenableBuilder<int>(
        valueListenable: session,
        builder: (_, n, child) => MaterialApp(
          key: ValueKey(n),
          debugShowCheckedModeBanner: false,
          title: 'Luna Studio',
          theme: lunaTheme(Brightness.light),
          darkTheme: lunaTheme(Brightness.dark),
          themeMode: mode,
          home: const Space(),
          routes: {
            '/music': (_) => const Studio(),
            for (final entry in sections.entries)
              '/${entry.key}': (_) => Notebook(entry.key),
          },
        ),
      ),
    ),
  );
}

class Studio extends StatefulWidget {
  const Studio({super.key});
  @override
  State<Studio> createState() => _StudioState();
}

class _StudioState extends State<Studio> with SingleTickerProviderStateMixin {
  final player = AudioPlayer(),
      metronomePlayer = AudioPlayer(),
      page = ScrollController(),
      neck = ScrollController();
  Ticker? scrollTicker;
  Duration? lastScrollTick;
  Timer? metronomeTimer;
  bool metronomeOn = false;
  int metronomeBeat = 0;
  final cache = <String, Uint8List>{};
  final lib = libraryData;
  List<Track> get tracks => lib.active;
  List<Song> get songs => tracks.map((t) => t.song).toList();
  Track get selected => tracks[current];
  bool busy = false;
  final filter = TextEditingController();
  int current = 0, pos = 0;
  bool playing = false, all = false, ready = false, blocked = false;
  String activeFolder = '*';
  String sortMode = 'manual';
  Timer? timer, scrollTimer;
  double textScale = 1.0, scrollSpeed = 28;
  bool autoScroll = false;
  Song get song => songs[current];
  void info(String s) {
    if (mounted)
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(s)));
  }

  @override
  void initState() {
    super.initState();
    scrollTicker = createTicker(scrollFrame);
    load();
  }

  void load() {
    ready = true;
    if (lib.drafts.isNotEmpty)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) recover();
      });
  }

  Future<bool> save() async {
    try {
      await commit();
      if (mounted) setState(() => blocked = false);
      return true;
    } catch (_) {
      if (mounted) setState(() => blocked = true);
      return false;
    }
  }

  Future<void> recover() async {
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Незбережені чернетки'),
        children: [
          for (final e in lib.drafts.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, e.key),
              child: Text(e.value.title.isEmpty ? 'Без назви' : e.value.title),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Пізніше'),
          ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    final draft = lib.drafts[id]!;
    final restore = await showDialog<bool>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: const Text('Відновити як окрему пісню?'),
        content: SingleChildScrollView(
          child: Text('${draft.title}\n${draft.body}\n${draft.memo}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Пізніше'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Відхилити'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Відновити'),
          ),
        ],
      ),
    );
    if (!mounted || restore == null) return;
    if (restore) {
      await edit(true, draft: draft, draftId: id);
    } else {
      lib.drafts.remove(id);
      await save();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    scrollTimer?.cancel();
    metronomeTimer?.cancel();
    scrollTicker?.dispose();
    filter.dispose();
    player.dispose();
    metronomePlayer.dispose();
    page.dispose();
    neck.dispose();
    super.dispose();
  }

  void reset() {
    timer?.cancel();
    scrollTimer?.cancel();
    scrollTicker?.stop();
    lastScrollTick = null;
    metronomeTimer?.cancel();
    metronomePlayer.stop();
    metronomeOn = false;
    autoScroll = false;
    playing = false;
    pos = 0;
    if (page.hasClients) page.jumpTo(0);
    if (neck.hasClients) neck.jumpTo(0);
  }

  Future<void> sound(List<int> midi) async {
    try {
      final data = cache.putIfAbsent(midi.join(','), () => strum(midi));
      await player.play(BytesSource(data, mimeType: 'audio/wav'));
    } catch (_) {
      info('Не вдалося увімкнути звук у цьому браузері');
    }
  }

  Future<void> custom(Chord c) async {
    if (playing) loop();
    final track = selected;
    final frets = [...fingering(c)];
    final result = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => LunaDialog(
          title: Text('Своя аплікатура · ${c.label}'),
          content: Column(
            children: [
              const Text(
                'Від басової струни до першої. × — заглушено, 0 — відкрита. Лади відносно капо.',
              ),
              for (int j = 0; j < 6; j++)
                Row(
                  children: [
                    Expanded(
                      child: Text('${6 - j} · ${notes[tuning[j] % 12]}'),
                    ),
                    IconButton(
                      onPressed: frets[j] < 0
                          ? null
                          : () => update(() => frets[j]--),
                      icon: const Icon(Icons.remove),
                    ),
                    SizedBox(
                      width: 32,
                      child: Text(
                        frets[j] < 0 ? '×' : '${frets[j]}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      onPressed: frets[j] >= 15
                          ? null
                          : () => update(() => frets[j]++),
                      icon: const Icon(Icons.add),
                    ),
                    Text(
                      frets[j] < 0 ? '–' : notes[(tuning[j] + frets[j]) % 12],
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
              onPressed: frets.any((f) => f >= 0)
                  ? () => Navigator.pop(ctx, frets)
                  : null,
              child: const Text('Для цієї пісні'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    track.fingers[c.label] = result;
    hit(pos);
    await save();
  }

  List<int> fingering(Chord c) => selected.fingers[c.label] ?? c.shape;
  void hit(int i) {
    final f = fingering(song.chords[i]);
    setState(() => pos = i);
    if (!lib.muted)
      sound([
        for (int j = 0; j < 6; j++)
          if (f[j] >= 0) tuning[j] + f[j] + capoOf(song.body),
      ]);
    if (neck.hasClients && f.any((n) => n >= 0)) {
      final offset =
          (f.where((v) => v >= 0).reduce((a, b) => a < b ? a : b) - 1) * 49.0;
      neck.jumpTo(offset.clamp(0.0, neck.position.maxScrollExtent));
    }
  }

  void scrollFrame(Duration elapsed) {
    if (!mounted || !autoScroll || !page.hasClients) return;
    final previous = lastScrollTick;
    lastScrollTick = elapsed;
    if (previous == null) return;
    final seconds = (elapsed - previous).inMicroseconds / 1000000;
    final next = page.offset + scrollSpeed * seconds;
    if (next >= page.position.maxScrollExtent) {
      stopAutoScroll();
    } else if (seconds > 0) {
      page.jumpTo(next);
    }
  }

  void stopAutoScroll() {
    scrollTicker?.stop();
    lastScrollTick = null;
    if (mounted && autoScroll) {
      setState(() => autoScroll = false);
    } else {
      autoScroll = false;
    }
  }

  void toggleAutoScroll() {
    if (autoScroll) {
      stopAutoScroll();
      return;
    }
    if (!page.hasClients || page.position.maxScrollExtent <= 0) {
      info('Пісня ще не потребує прокручування.');
      return;
    }
    lastScrollTick = null;
    setState(() => autoScroll = true);
    scrollTicker?.start();
  }

  void startMetronome() {
    metronomeTimer?.cancel();
    metronomeBeat = 0;
    final compound =
        song.meterDenominator == 8 &&
        song.meterNumerator >= 6 &&
        song.meterNumerator % 3 == 0;
    final interval = Duration(
      milliseconds:
          (60000 / song.bpm * 4 / song.meterDenominator * (compound ? 3 : 1))
              .round()
              .clamp(1, 60000)
              .toInt(),
    );
    metronomeTick();
    metronomeTimer = Timer.periodic(interval, (_) => metronomeTick());
  }

  Future<void> metronomeTick() async {
    if (!metronomeOn) return;
    final compound =
        song.meterDenominator == 8 &&
        song.meterNumerator >= 6 &&
        song.meterNumerator % 3 == 0;
    final midi = metronomeBeat == 0
        ? 84
        : compound
        ? 80
        : 76;
    try {
      final data = cache.putIfAbsent('click-$midi', () => clickSample(midi));
      await metronomePlayer.play(BytesSource(data, mimeType: 'audio/wav'));
    } catch (_) {}
    final beatsPerBar = compound
        ? song.meterNumerator ~/ 3
        : song.meterNumerator;
    metronomeBeat = (metronomeBeat + 1) % beatsPerBar;
  }

  void toggleMetronome() {
    if (metronomeOn) {
      metronomeTimer?.cancel();
      metronomePlayer.stop();
      setState(() => metronomeOn = false);
      return;
    }
    setState(() => metronomeOn = true);
    startMetronome();
  }

  void loop() {
    timer?.cancel();
    setState(() => playing = !playing);
    if (!playing) {
      player.stop();
      stopAutoScroll();
      return;
    }
    hit(pos);
    timer = Timer.periodic(
      Duration(milliseconds: (240000 / song.bpm).round()),
      (_) => hit((pos + 1) % song.chords.length),
    );
  }

  Future<void> editRhythm() async {
    var globalType = song.rhythmType;
    var globalPattern = song.rhythmPattern.isEmpty
        ? ['down', 'rest', 'down', 'down']
        : [...song.rhythmPattern];
    final overrides = <String, dynamic>{
      for (final entry in song.sectionRhythms.entries)
        entry.key: Map<String, dynamic>.from(entry.value as Map),
    };
    var selectedSection = '';
    var type = globalType;
    var pattern = [...globalPattern];
    var customSection = false;
    var numerator = song.meterNumerator;
    var denominator = song.meterDenominator;
    const strumOptions = ['down', 'rest', 'up'];
    const pickOptions = ['6', '5', '4', '3', '2', '1'];

    String symbol(String value) => switch (value) {
      'down' => '↓',
      'up' => '↑',
      'rest' => '—',
      _ => value,
    };

    void storeCurrent() {
      if (selectedSection.isEmpty) {
        globalType = type;
        globalPattern = [...pattern];
      } else if (customSection) {
        overrides[selectedSection] = {
          'type': type,
          'pattern': [...pattern],
        };
      } else {
        overrides.remove(selectedSection);
      }
    }

    void loadSection(String name) {
      selectedSection = name;
      if (name.isEmpty) {
        customSection = false;
        type = globalType;
        pattern = [...globalPattern];
        return;
      }
      final raw = overrides[name];
      if (raw is Map) {
        customSection = true;
        type = raw['type'] as String? ?? globalType;
        pattern = List<String>.from(raw['pattern'] ?? globalPattern);
      } else {
        customSection = false;
        type = globalType;
        pattern = [...globalPattern];
      }
    }

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Ритм пісні', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedSection,
                  decoration: const InputDecoration(
                    labelText: 'Для якої частини',
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Уся пісня')),
                    for (final name in song.sectionNames)
                      DropdownMenuItem(value: name, child: Text(name)),
                  ],
                  onChanged: (value) {
                    storeCurrent();
                    update(() => loadSection(value ?? ''));
                  },
                ),
                if (selectedSection.isNotEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Окремий ритм для цієї частини'),
                    subtitle: const Text(
                      'Якщо вимкнено — використовується основний ритм',
                    ),
                    value: customSection,
                    onChanged: (value) => update(() {
                      customSection = value;
                      type = globalType;
                      pattern = [...globalPattern];
                    }),
                  ),
                const SizedBox(height: 8),
                IgnorePointer(
                  ignoring: selectedSection.isNotEmpty && !customSection,
                  child: Opacity(
                    opacity: selectedSection.isNotEmpty && !customSection
                        ? .55
                        : 1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'strum',
                              label: Text('Бій'),
                              icon: Icon(Icons.keyboard_double_arrow_down),
                            ),
                            ButtonSegment(
                              value: 'picking',
                              label: Text('Перебір'),
                              icon: Icon(Icons.multiline_chart),
                            ),
                          ],
                          selected: {type},
                          showSelectedIcon: false,
                          onSelectionChanged: (values) => update(() {
                            final nextType = values.first;
                            if (nextType != type) {
                              type = nextType;
                              pattern = type == 'strum'
                                  ? ['down', 'rest', 'down', 'down']
                                  : ['5', '3', '2', '1', '2', '3'];
                            }
                          }),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Text(
                              'Розмір',
                              style: Theme.of(ctx).textTheme.titleSmall,
                            ),
                            const Spacer(),
                            DropdownButton<int>(
                              value: numerator,
                              items: [
                                for (int n = 2; n <= 12; n++)
                                  DropdownMenuItem(value: n, child: Text('$n')),
                              ],
                              onChanged: (value) =>
                                  update(() => numerator = value ?? 4),
                            ),
                            const Text(' / '),
                            DropdownButton<int>(
                              value: denominator,
                              items: const [2, 4, 8, 16]
                                  .map(
                                    (n) => DropdownMenuItem(
                                      value: n,
                                      child: Text('$n'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) =>
                                  update(() => denominator = value ?? 4),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          type == 'strum'
                              ? 'Послідовність ударів'
                              : 'Послідовність струн',
                        ),
                        if (pattern.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Додай кроки, щоб створити малюнок.'),
                          ),
                        for (final entry in pattern.asMap().entries)
                          Row(
                            children: [
                              Text(
                                '${entry.key + 1}.',
                                style: TextStyle(color: context.soft),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Пересунути ліворуч',
                                onPressed: entry.key == 0
                                    ? null
                                    : () => update(() {
                                        final value = pattern.removeAt(
                                          entry.key,
                                        );
                                        pattern.insert(entry.key - 1, value);
                                      }),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              Expanded(
                                child: PopupMenuButton<String>(
                                  onSelected: (value) =>
                                      update(() => pattern[entry.key] = value),
                                  itemBuilder: (_) => [
                                    for (final value
                                        in (type == 'strum'
                                            ? strumOptions
                                            : pickOptions))
                                      PopupMenuItem(
                                        value: value,
                                        child: Text(
                                          type == 'strum'
                                              ? symbol(value)
                                              : 'Струна $value',
                                        ),
                                      ),
                                  ],
                                  child: Chip(
                                    avatar: Icon(
                                      type == 'strum'
                                          ? Icons.arrow_downward
                                          : Icons.music_note,
                                    ),
                                    label: Text(
                                      type == 'strum'
                                          ? symbol(entry.value)
                                          : 'Струна ${entry.value}',
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Пересунути праворуч',
                                onPressed: entry.key >= pattern.length - 1
                                    ? null
                                    : () => update(() {
                                        final value = pattern.removeAt(
                                          entry.key,
                                        );
                                        pattern.insert(entry.key + 1, value);
                                      }),
                                icon: const Icon(Icons.chevron_right),
                              ),
                              IconButton(
                                tooltip: 'Видалити крок',
                                onPressed: () =>
                                    update(() => pattern.removeAt(entry.key)),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        OutlinedButton.icon(
                          onPressed: pattern.length >= 32
                              ? null
                              : () => update(
                                  () => pattern.add(
                                    type == 'strum' ? 'down' : '5',
                                  ),
                                ),
                          icon: const Icon(Icons.add),
                          label: const Text('Додати крок'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Скасувати'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Зберегти ритм'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || saved != true) return;
    storeCurrent();
    setState(() {
      song.rhythmType = globalType;
      song.rhythmPattern = globalPattern;
      song.sectionRhythms = overrides;
      song.meterNumerator = numerator;
      song.meterDenominator = denominator;
    });
    await save();
    if (metronomeOn) startMetronome();
  }

  Future<void> edit(
    bool fresh, {
    Song? draft,
    String? draftId,
    bool paste = false,
  }) async {
    if (busy) return;
    if (playing) loop();
    final id = draftId ?? newId();
    final result = await Navigator.push<Song>(
      context,
      MaterialPageRoute(
        builder: (_) => Editor(
          draft ?? (fresh ? Song('', '', '') : song),
          id,
          fresh ? 'Нова пісня' : stateOf(selected),
          paste: paste,
          original: fresh ? null : selected,
        ),
      ),
    );
    if (!mounted) return;
    if (result == null) {
      setState(() {});
      return;
    }
    setState(() {
      reset();
      if (fresh) {
        lib.tracks.add(
          Track(
            result,
            folder:
                activeFolder == '*' ||
                    activeFolder == '@all' ||
                    activeFolder.isEmpty
                ? ''
                : activeFolder,
          ),
        );
        current = tracks.length - 1;
        filter.clear();
      } else {
        selected.remember(song);
        selected.song = result;
      }
    });
    final savedDraft = lib.drafts.remove(id);
    if (!await save()) {
      if (savedDraft != null) lib.drafts[id] = savedDraft;
      return;
    }
    if (mounted && lib.afterSave && vault.uid.isNotEmpty && !selected.private)
      await sync(false);
  }

  Future<void> sync(bool all) async {
    if (busy) return;
    if (vault.uid.isEmpty) {
      await cloud(false);
      return;
    }
    if (playing) loop();
    setState(() => busy = true);
    final keep = songs.isEmpty ? null : selected;
    await syncLibrary(context, only: all ? null : keep);
    if (!mounted) return;
    setState(() {
      busy = false;
      reset();
      current = keep == null
          ? 0
          : tracks.indexOf(keep).clamp(0, tracks.length - 1);
    });
    info(syncMessage);
  }

  Widget binButton() {
    final count = lib.tracks.where((t) => t.trash).length;
    return IconButton(
      tooltip: 'Кошик ($count)',
      onPressed: bin,
      icon: Badge.count(
        count: count,
        isLabelVisible: count > 0,
        child: const Icon(Icons.delete_outline),
      ),
    );
  }

  Future<void> addSong() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const ActionList('Додати пісню', [
        (id: 0, icon: Icons.edit_outlined, label: 'Написати з нуля'),
        (id: 1, icon: Icons.content_paste, label: 'Вставити текст з акордами'),
        (id: 2, icon: Icons.file_upload_outlined, label: 'Імпортувати файл'),
        (id: 3, icon: Icons.sync, label: 'Синхронізувати всю бібліотеку'),
      ]),
    );
    if (!mounted || choice == null) return;
    if (choice == 0) await edit(true);
    if (choice == 1) await edit(true, paste: true);
    if (choice == 2) await backup(false);
    if (choice == 3) await sync(true);
  }

  Future<void> purge(List<Track> items) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: Text(
          items.length == 1
              ? 'Видалити «${items.first.song.title}»?'
              : 'Очистити кошик?',
        ),
        content: Text(
          'Пісень до видалення · ${items.length}. З пристрою також зникнуть їхні нотатки та історія. Скасувати дію не можна. Хмарні копії залишаться. Лише новіші версії можуть з’явитися знову.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.colors.error,
              foregroundColor: ctx.colors.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_forever),
            label: const Text('Видалити назавжди'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    final old = [...lib.tracks], removed = {...lib.removed};
    setState(() => busy = true);
    for (final t in items) {
      lib.purge(t);
    }
    final ok = await save();
    if (!ok) {
      lib.tracks
        ..clear()
        ..addAll(old);
      lib.removed
        ..clear()
        ..addAll(removed);
    }
    if (!mounted) return;
    setState(() => busy = false);
    info(
      ok
          ? 'Видалено з пристрою · ${items.length}'
          : 'Видалення скасовано. Не вдалося зберегти зміни.',
    );
  }

  Future<void> importSongs(List<Song> batch) async {
    final seen = lib.tracks.map((t) => signature(t.song)).toSet();
    final names = lib.tracks
        .map((t) => t.song.title.trim().toLowerCase())
        .toSet();
    final add = <Song>[];
    int binMatches = 0, sameNames = 0;
    for (final song in batch) {
      if (!seen.add(signature(song))) {
        if (lib.match(song)?.trash == true) binMatches++;
        continue;
      }
      if (!names.add(song.title.trim().toLowerCase())) sameNames++;
      add.add(song);
    }
    final choice = await showDialog<int>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: const Text('Імпорт пісень'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Нові · ${add.length}    Пропущено копій · ${batch.length - add.length}',
            ),
            if (binMatches > 0)
              Text('У кошику · $binMatches. Віднови їх окремо.'),
            if (sameNames > 0)
              Text(
                'Збігів назв · $sameNames. Різні версії збережуться окремо.',
              ),
            for (final s in add.take(10))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.music_note),
                title: Text(s.title),
              ),
            if (add.length > 10) Text('І ще ${add.length - 10}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Закрити'),
          ),
          if (binMatches > 0)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 1),
              child: const Text('До кошика'),
            ),
          if (add.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 2),
              child: Text('Додати · ${add.length}'),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 1) {
      await bin();
      return;
    }
    final before = current;
    final added = add
        .map(
          (s) => Track(
            s,
            folder:
                activeFolder == '*' ||
                    activeFolder == '@all' ||
                    activeFolder.isEmpty
                ? ''
                : activeFolder,
          ),
        )
        .toList();
    setState(() {
      busy = true;
      reset();
      current = tracks.length;
      lib.tracks.addAll(added);
    });
    final ok = await save();
    if (!ok) {
      lib.tracks.removeWhere(added.contains);
      current = before;
    }
    if (!mounted) return;
    setState(() => busy = false);
    info(
      ok
          ? 'Додано пісень · ${add.length}'
          : 'Імпорт скасовано. Не вдалося записати дані.',
    );
  }

  Future<void> bin() async {
    final items = lib.tracks.where((t) => t.trash).toList();
    final restore = await showDialog<Object>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: Text('Кошик · ${items.length}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (items.isEmpty) const Icon(Icons.delete_outline, size: 44),
            Text(
              items.isEmpty
                  ? 'Кошик порожній. Тут з’являться пісні, видалені на цьому пристрої.'
                  : 'Пісні з цього пристрою. Хмарні копії залишаються без змін.',
            ),
            for (final t in items) ...[
              const Divider(height: 24),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.music_note_outlined, color: ctx.violet),
                title: Text(t.song.title),
                subtitle: Text(
                  readableNotes(t.song.body),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(ctx, t),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.restore),
                label: const Text('Відновити'),
                onPressed: () => Navigator.pop(ctx, t),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pop(ctx, [t]),
                icon: const Icon(Icons.delete_forever_outlined),
                label: const Text('Видалити назавжди'),
              ),
            ],
          ],
        ),
        actions: [
          if (items.length > 1)
            TextButton.icon(
              icon: const Icon(Icons.delete_sweep),
              onPressed: () => Navigator.pop(ctx, items),
              label: const Text('Очистити кошик'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Закрити'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (restore is List<Track>) await purge(restore);
    if (restore is Track) await moveTrack(restore, false);
  }

  List<Track> get visibleTracks {
    final rows = tracks
        .where(
          (t) =>
              (lib.flatView ||
                  activeFolder == '@all' ||
                  (activeFolder == '*' || activeFolder.isEmpty
                      ? t.folder.isEmpty
                      : t.folder == activeFolder)) &&
              matchesTitle(t.song.title, filter.text),
        )
        .toList();
    switch (sortMode) {
      case 'title':
        rows.sort(
          (a, b) =>
              a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase()),
        );
        break;
      case 'title_desc':
        rows.sort(
          (a, b) =>
              b.song.title.toLowerCase().compareTo(a.song.title.toLowerCase()),
        );
        break;
      case 'recent':
        rows.sort((a, b) => b.checked.compareTo(a.checked));
        break;
    }
    return rows;
  }

  Future<void> createFolder() async {
    final name = TextEditingController();
    final parentId =
        activeFolder == '*' || activeFolder == '@all' || activeFolder.isEmpty
        ? null
        : activeFolder;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Нова папка'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Назва папки'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, name.text.trim()),
            child: const Text('Створити'),
          ),
        ],
      ),
    );
    name.dispose();
    if (!mounted || value == null || value.isEmpty) return;
    Folder folder;
    try {
      folder = lib.createFolder(value, parentId: parentId);
    } catch (_) {
      info('У цій папці вже є каталог із такою назвою.');
      return;
    }
    if (!await save()) {
      lib.folders.remove(folder);
      info('Не вдалося зберегти папку.');
      return;
    }
    setState(() => activeFolder = folder.id);
  }

  Future<void> manageFolder(Folder folder) async {
    final name = TextEditingController(text: folder.name);
    final action = await showDialog<Object>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Папка · ${folder.name}'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Назва'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Видалити папку…'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, name.text.trim()),
            child: const Text('Зберегти'),
          ),
        ],
      ),
    );
    final renamed = name.text.trim();
    name.dispose();
    if (!mounted || action == null) return;
    final previousFolder = activeFolder;
    final oldFolders = [
      for (final item in lib.folders) Folder.from(item.toJson()),
    ];
    final oldAssignments = {for (final t in lib.tracks) t: t.folder};
    final oldTrash = {for (final t in lib.tracks) t: t.trash};
    if (action == true) {
      final choice = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Що зробити з вмістом «${folder.name}»?'),
          content: const Text('Дія охопить усі вкладені папки та пісні.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Скасувати'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 0),
              child: const Text('Перенести пісні до батьківської папки'),
            ),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(ctx, 1),
              child: const Text('Перемістити пісні в кошик'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null) return;
      final ids = {folder.id, ...lib.descendantsOf(folder.id).map((f) => f.id)};
      if (choice == 0) {
        for (final track in lib.tracks) {
          if (ids.contains(track.folder)) track.folder = folder.parentId ?? '';
        }
      } else {
        for (final track in lib.tracks) {
          if (ids.contains(track.folder)) {
            track.trash = true;
            track.folder = '';
          }
        }
      }
      lib.folders.removeWhere((f) => ids.contains(f.id));
      if (ids.contains(activeFolder)) activeFolder = folder.parentId ?? '*';
    } else {
      if (renamed.isEmpty) {
        info('Назва папки не може бути порожньою.');
        return;
      }
      try {
        lib.renameFolder(folder.id, renamed);
      } catch (_) {
        info('У батьківській папці вже є каталог із такою назвою.');
        return;
      }
    }
    if (!await save()) {
      lib.folders
        ..clear()
        ..addAll(oldFolders);
      for (final entry in oldAssignments.entries) {
        entry.key.folder = entry.value;
      }
      for (final entry in oldTrash.entries) {
        entry.key.trash = entry.value;
      }
      activeFolder = previousFolder;
      setState(() {});
      info('Не вдалося зберегти зміни папки.');
      return;
    }
    setState(() {});
    info(action == true ? 'Папку видалено.' : 'Папку перейменовано.');
  }

  Future<void> moveToFolder(Track track, String folderId) async {
    if (track.folder == folderId || busy) return;
    final old = track.folder;
    setState(() => track.folder = folderId);
    if (!await save()) {
      track.folder = old;
      setState(() {});
      info('Переміщення не збережено.');
      return;
    }
    setState(() {});
    info(
      folderId.isEmpty
          ? 'Пісню переміщено до кореня бібліотеки.'
          : 'Пісню переміщено до «${lib.folderPath(folderId)}».',
    );
  }

  Future<void> reorderFolderDialog() async {
    final parentId =
        activeFolder == '*' || activeFolder == '@all' || activeFolder.isEmpty
        ? null
        : activeFolder;
    final original = lib
        .childrenOf(parentId)
        .map((folder) => folder.id)
        .toList();
    if (original.length < 2) {
      info('Тут поки немає кількох папок для сортування.');
      return;
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Порядок папок'),
          content: SizedBox(
            width: 420,
            height: 420,
            child: ReorderableListView(
              onReorder: (oldIndex, newIndex) {
                lib.reorderFolders(parentId, oldIndex, newIndex);
                update(() {});
              },
              children: [
                for (final folder in lib.childrenOf(parentId))
                  ListTile(
                    key: ValueKey(folder.id),
                    leading: const Icon(Icons.drag_handle),
                    title: Text(folder.name),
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
              child: const Text('Зберегти порядок'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (result != true) {
      for (var index = 0; index < original.length; index++) {
        lib.folderById(original[index])?.order = index;
      }
      setState(() {});
      return;
    }
    if (!await save()) {
      for (var index = 0; index < original.length; index++) {
        lib.folderById(original[index])?.order = index;
      }
      setState(() {});
      info('Не вдалося зберегти порядок папок.');
      return;
    }
    setState(() {});
  }

  Future<void> moveFolderTo(Folder source, Folder destination) async {
    if (!lib.canMoveFolder(source.id, destination.id)) {
      info('Не можна створити цикл або дубльовану назву в цільовій папці.');
      return;
    }
    final oldParent = source.parentId;
    final oldOrder = source.order;
    lib.moveFolder(source.id, destination.id);
    if (!await save()) {
      source.parentId = oldParent;
      source.order = oldOrder;
      setState(() {});
      info('Переміщення папки не збережено.');
      return;
    }
    setState(() {});
    info('Папку переміщено до «${lib.folderPath(destination.id)}».');
  }

  Future<void> chooseTrackFolder(Track track) async {
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Перемістити пісню'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Корінь бібліотеки'),
                onTap: () => Navigator.pop(ctx, ''),
              ),
              for (final folder in lib.folders)
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(lib.folderPath(folder.id)),
                  selected: track.folder == folder.id,
                  onTap: () => Navigator.pop(ctx, folder.id),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
        ],
      ),
    );
    if (target != null) await moveToFolder(track, target);
  }

  Future<void> moveTrack(Track track, bool trash) async {
    if (busy || track.trash == trash || !lib.tracks.contains(track)) return;
    if (!trash &&
        tracks.any((t) => signature(t.song) == signature(track.song))) {
      info('Така пісня вже є в бібліотеці. Копія залишилась у кошику.');
      return;
    }
    final previous = current;
    reset();
    setState(() {
      busy = true;
      track.trash = trash;
      current = trash
          ? (tracks.isEmpty ? 0 : current.clamp(0, tracks.length - 1))
          : tracks.indexOf(track);
    });
    final ok = await save();
    if (!ok) track.trash = !trash;
    if (!mounted) return;
    setState(() {
      busy = false;
      if (!ok) current = previous;
      if (ok && !trash) filter.clear();
    });
    if (!ok) {
      info('Не вдалося записати зміни. Дію скасовано.');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(trash ? 'Пісню переміщено в кошик' : 'Пісню відновлено'),
        action: trash
            ? SnackBarAction(
                label: 'Повернути',
                onPressed: () {
                  if (mounted &&
                      lib == libraryData &&
                      lib.tracks.contains(track))
                    moveTrack(track, false);
                },
              )
            : null,
      ),
    );
  }

  Future<void> action(int value) async {
    if (value == 4) {
      await recover();
      return;
    }
    final t = selected;
    if (value == 0) {
      t.private = !t.private;
    }
    if (value == 1) {
      final old = await showDialog<Song>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Відновити попередню версію'),
          children: [
            for (final s in t.history)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, s),
                child: Text(
                  '${s.title} · ${s.bpm} BPM\n${s.body}',
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      );
      if (old == null || !mounted) return;
      reset();
      t.remember(t.song);
      t.song = cloneSong(old);
    }
    if (value == 2) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => LunaDialog(
          title: const Text('Перемістити в кошик?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline, size: 40, color: ctx.colors.error),
              const SizedBox(height: 12),
              Text(
                '«${t.song.title}» зникне з бібліотеки цього пристрою. Відновити пісню можна в кошику. Хмарна копія залишиться без змін.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Скасувати'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.delete_outline),
              label: const Text('У кошик'),
            ),
          ],
        ),
      );
      if (yes == true && mounted) await moveTrack(t, true);
      return;
    }
    setState(() {});
    await save();
  }

  Future<void> backup(bool write, {bool single = false}) async {
    try {
      if (write) {
        await FilePicker.platform.saveFile(
          dialogTitle: 'Резервна копія',
          fileName: single
              ? 'Luna-song.json'
              : 'Luna-${DateTime.now().millisecondsSinceEpoch}.json',
          bytes: Uint8List.fromList(
            utf8.encode(single ? shareScore(song) : pack(songs)),
          ),
        );
      } else {
        final file = await FilePicker.platform.pickFiles(
          withData: true,
          type: FileType.custom,
          allowedExtensions: ['json', 'txt', 'cho', 'chordpro', 'crd', 'pro'],
        );
        if (file == null || !mounted) return;
        final src = file.files.single;
        final text = utf8.decode(src.bytes!);
        if (src.extension?.toLowerCase() == 'json') {
          await importSongs(unpack(text));
        } else {
          final title = RegExp(
            r'^\s*\{(?:title|t):\s*(.+?)\}\s*$',
            multiLine: true,
            caseSensitive: false,
          );
          final name = title.firstMatch(text)?[1] ?? src.name.split('.').first;
          await edit(
            true,
            draft: Song(
              name,
              convertScore(text.replaceFirst(title, '').trim()),
              '',
            ),
          );
        }
      }
    } catch (_) {
      info('Перевір файл. Підтримуються TXT і ChordPro у UTF-8 або JSON Luna.');
    }
  }

  Future<void> cloud(bool drawer) async {
    if (drawer) Navigator.pop(context);
    if (playing) loop();
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CloudPage()),
    );
    if (mounted)
      setState(() {
        reset();
      });
  }

  Widget library(bool drawer) {
    final rows = visibleTracks;
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverList.list(
            children: [
              const SizedBox(height: 12),
              ListTile(
                leading: const OrbitMark(size: 38),
                trailing: const ThemeButton(),
                title: const Text(
                  'Luna',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                onTap: () {
                  if (drawer) Navigator.pop(context);
                  Navigator.popUntil(context, (r) => r.isFirst);
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      if (drawer) Navigator.pop(context);
                      addSong();
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Додати пісню'),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: const Text('Нова папка'),
                onTap: createFolder,
              ),
              if (!lib.flatView)
                ListTile(
                  leading: const Icon(Icons.reorder),
                  title: const Text('Упорядкувати папки'),
                  onTap: reorderFolderDialog,
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Кошик'),
                trailing: Text(
                  lib.tracks.where((t) => t.trash).length.toString(),
                ),
                onTap: () {
                  if (drawer) Navigator.pop(context);
                  bin();
                },
              ),
              if (kIsWeb)
                ListTile(
                  leading: Icon(Icons.cloud_outlined, color: context.sea),
                  title: Text(
                    vault.uid.isEmpty
                        ? 'Гість · Увійти'
                        : 'Профіль · ${lib.pending} змін',
                  ),
                  onTap: () => cloud(drawer),
                ),
              if (kIsWeb && vault.uid.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.sync),
                  title: const Text('Синхронізувати все'),
                  onTap: () {
                    if (drawer) Navigator.pop(context);
                    sync(true);
                  },
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                child: TextField(
                  controller: filter,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Пошук пісень',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: DropdownButtonFormField<String>(
                  value: sortMode,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Сортування',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'manual',
                      child: Text('Початковий порядок'),
                    ),
                    DropdownMenuItem(
                      value: 'title',
                      child: Text('Назва · А—Я'),
                    ),
                    DropdownMenuItem(
                      value: 'title_desc',
                      child: Text('Назва · Я—А'),
                    ),
                    DropdownMenuItem(
                      value: 'recent',
                      child: Text('Нещодавно звірені'),
                    ),
                  ],
                  onChanged: (v) => setState(() => sortMode = v ?? 'manual'),
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                dense: true,
                title: const Text('Перегляд без папок'),
                subtitle: const Text('Показувати всі пісні одним списком'),
                value: lib.flatView,
                onChanged: (value) async {
                  lib.flatView = value;
                  if (value) activeFolder = '*';
                  if (!await save()) lib.flatView = !value;
                  if (mounted) setState(() {});
                },
              ),
              if (!lib.flatView)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('Папки'),
                            selected: activeFolder == '*',
                            onSelected: (_) =>
                                setState(() => activeFolder = '*'),
                          ),
                          ChoiceChip(
                            label: Text('Усі пісні · ${tracks.length}'),
                            selected: activeFolder == '@all',
                            onSelected: (_) =>
                                setState(() => activeFolder = '@all'),
                          ),
                          ChoiceChip(
                            label: Text(
                              'Без папки · ${tracks.where((t) => t.folder.isEmpty).length}',
                            ),
                            selected: activeFolder.isEmpty,
                            onSelected: (_) =>
                                setState(() => activeFolder = ''),
                          ),
                          if (activeFolder.isNotEmpty &&
                              activeFolder != '*' &&
                              activeFolder != '@all')
                            ActionChip(
                              avatar: const Icon(Icons.arrow_upward),
                              label: Text(
                                lib.folderById(activeFolder)?.parentId == null
                                    ? 'Усі папки'
                                    : lib.folderPath(
                                        lib.folderById(activeFolder)!.parentId!,
                                      ),
                              ),
                              onPressed: () => setState(
                                () => activeFolder =
                                    lib.folderById(activeFolder)?.parentId ??
                                    '*',
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (activeFolder != '' && activeFolder != '@all')
                        for (final folder in lib.childrenOf(
                          activeFolder == '*' ? null : activeFolder,
                        ))
                          DragTarget<Track>(
                            onAcceptWithDetails: (details) =>
                                moveToFolder(details.data, folder.id),
                            builder: (context, candidates, rejected) =>
                                DragTarget<Folder>(
                                  onAcceptWithDetails: (details) =>
                                      moveFolderTo(details.data, folder),
                                  builder:
                                      (
                                        context,
                                        folderCandidates,
                                        folderRejected,
                                      ) => LongPressDraggable<Folder>(
                                        data: folder,
                                        feedback: Material(
                                          color: Colors.transparent,
                                          child: Chip(
                                            avatar: const Icon(Icons.folder),
                                            label: Text(folder.name),
                                          ),
                                        ),
                                        child: Card(
                                          margin: const EdgeInsets.only(
                                            bottom: 6,
                                          ),
                                          color:
                                              candidates.isNotEmpty ||
                                                  folderCandidates.isNotEmpty
                                              ? context.colors.primaryContainer
                                              : context.paper,
                                          child: ListTile(
                                            leading: Icon(
                                              Icons.folder_outlined,
                                              color: context.violet,
                                            ),
                                            title: Text(
                                              folder.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            subtitle: Text(
                                              '${lib.childrenOf(folder.id).length} папок · ${tracks.where((t) => t.folder == folder.id).length} пісень',
                                            ),
                                            trailing: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.chevron_right),
                                                PopupMenuButton<String>(
                                                  tooltip: 'Керувати папкою',
                                                  onSelected: (_) =>
                                                      manageFolder(folder),
                                                  itemBuilder: (_) => const [
                                                    PopupMenuItem(
                                                      value: 'manage',
                                                      child: Text(
                                                        'Перейменувати або видалити',
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                            onTap: () => setState(
                                              () => activeFolder = folder.id,
                                            ),
                                          ),
                                        ),
                                      ),
                                ),
                          ),
                    ],
                  ),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text(
                  'Відкрий папку, щоб побачити її вміст. Перетягни пісню на папку або скористайся ручним переміщенням.',
                ),
              ),
            ],
          ),
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final track = rows[i];
              final originalIndex = tracks.indexOf(track);
              return LongPressDraggable<Track>(
                data: track,
                feedback: Material(
                  color: Colors.transparent,
                  child: Chip(
                    avatar: const Icon(Icons.music_note),
                    label: Text(track.song.title),
                  ),
                ),
                childWhenDragging: Opacity(
                  opacity: .35,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 2,
                    ),
                    child: ListTile(title: Text(track.song.title)),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 2,
                  ),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: identical(selected, track),
                    selectedTileColor: context.colors.primaryContainer,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: CustomPaint(
                        size: const Size.square(42),
                        painter: Dusk(i),
                      ),
                    ),
                    title: Text(
                      track.song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        if (track.folder.isNotEmpty)
                          lib.folderPath(track.folder),
                        stateOf(track),
                      ].join(' · '),
                      style: TextStyle(color: context.soft, fontSize: 12),
                    ),
                    trailing: IconButton(
                      tooltip: 'Вибрати папку для переміщення',
                      icon: const Icon(Icons.drive_file_move_outline),
                      onPressed: () => chooseTrackFolder(track),
                    ),
                    onTap: () {
                      setState(() {
                        reset();
                        current = originalIndex;
                      });
                      if (drawer) Navigator.pop(context);
                    },
                  ),
                ),
              );
            },
          ),
          if (rows.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('У цій папці поки немає пісень.'),
                ),
              ),
            ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const Divider(),
                ActionMenu(
                  'Імпорт та експорт',
                  const [
                    (id: 0, icon: Icons.ios_share, label: 'Пісня без нотаток'),
                    (
                      id: 1,
                      icon: Icons.inventory_2_outlined,
                      label: 'Усі пісні з нотатками',
                    ),
                    (
                      id: 2,
                      icon: Icons.file_upload_outlined,
                      label: 'Імпорт · TXT, ChordPro, JSON',
                    ),
                  ],
                  (i) => backup(i != 2, single: i == 0),
                  files: true,
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String uniqueChordCountLabel(int count) {
    final lastTwo = count % 100;
    final last = count % 10;
    if (last == 1 && lastTwo != 11) return '$count різний акорд';
    if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) {
      return '$count різні акорди';
    }
    return '$count різних акордів';
  }

  String rhythmLabel(String type, List<String> pattern) {
    const symbols = {'down': '↓', 'up': '↑', 'rest': '—'};
    final values = pattern
        .map((value) {
          if (type == 'strum') return symbols[value] ?? value;
          return value;
        })
        .join('   ');
    return '${type == 'strum' ? 'Бій' : 'Перебір'} · $values';
  }

  Widget sheet() {
    int ix = 0;
    final lines = <Widget>[];
    for (final line in song.body.split('\n')) {
      if (capoLine.hasMatch(line)) continue;
      final heading = section.firstMatch(line);
      if (heading != null) {
        final sectionName = heading[1]!.trim();
        final override = song.sectionRhythms[sectionName];
        if (override is Map) {
          final type = override['type'] as String? ?? song.rhythmType;
          final pattern = List<String>.from(override['pattern'] ?? const []);
          if (pattern.isNotEmpty) {
            lines.add(
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(
                  rhythmLabel(type, pattern),
                  style: TextStyle(color: context.sea, fontSize: 12),
                ),
              ),
            );
          }
        }
        lines.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Text(
              heading[1]!.trim().toUpperCase(),
              style: TextStyle(
                color: context.soft,
                fontSize: 12,
                letterSpacing: 1.8,
              ),
            ),
          ),
        );
        continue;
      }
      final words = <Widget>[];
      String? chord;
      for (final text
          in line
              .splitMapJoin(token, onMatch: (m) => '\u0001${m[1]}\u0001')
              .split('\u0001')
              .asMap()
              .entries) {
        if (text.key.isOdd) {
          chord = Chord.parse(text.value, song.shift)?.label;
          if (chord == null) words.add(Text('[${text.value}]'));
          continue;
        }
        final i = chord == null ? -1 : ix++;
        final parts = text.value.split(' ');
        if (i >= 0 && parts.length > 1 && parts.first.length < 3) {
          parts[0] = '${parts[0]} ${parts[1]}';
          parts.removeAt(1);
        }
        for (int k = 0; k < parts.length; k++) {
          final has = k == 0 && i >= 0;
          if (!has && parts[k].isEmpty && k == parts.length - 1) continue;
          words.add(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (line.contains('['))
                  SizedBox(
                    height: 31,
                    child: has
                        ? InkWell(
                            onTap: () => hit(i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: i == pos
                                    ? context.violet
                                    : context.violet.withAlpha(22),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                chord!,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: i == pos
                                      ? context.colors.onPrimary
                                      : context.violet,
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                if (parts[k].isNotEmpty || k < parts.length - 1)
                  Text(
                    parts[k] + (k < parts.length - 1 ? ' ' : ''),
                    style: TextStyle(fontSize: 18 * textScale, height: 1.6),
                  ),
              ],
            ),
          );
        }
      }
      lines.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(runSpacing: 5, children: words),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...lines,
        if (song.memo.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: context.sea, width: 2)),
            ),
            child: Text(
              song.memo,
              style: TextStyle(
                color: context.soft,
                height: 1.5,
                fontSize: 14 * textScale,
              ),
            ),
          ),
      ],
    );
  }

  Widget lab(Chord c) {
    final f = fingering(c);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.paper,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq, color: context.sea),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Гітарна лабораторія',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                ),
              ),
              IconButton(
                tooltip: lib.muted ? 'Акорди заглушено' : 'Зіграти',
                onPressed: () => hit(pos),
                icon: Icon(
                  lib.muted ? Icons.volume_off : Icons.volume_up_outlined,
                ),
              ),
            ],
          ),
          const Divider(height: 28),
          Wrap(
            alignment: WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(
                c.label,
                style: TextStyle(
                  fontSize: 32,
                  color: context.violet,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                c.tones.map((v) => notes[v]).join('   ·   '),
                style: TextStyle(color: context.soft),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            children: [
              for (int i = 0; i < c.shapes.length; i++)
                ChoiceChip(
                  label: Text('Вар. ${i + 1}'),
                  selected: f.join(",") == c.shapes[i].join(","),
                  onSelected: (_) {
                    selected.fingers[c.label] = [...c.shapes[i]];
                    save();
                    hit(pos);
                  },
                ),
              ActionChip(
                avatar: const Icon(Icons.tune),
                label: const Text('Своя'),
                onPressed: () => custom(c),
              ),
            ],
          ),
          Text(
            'Аплікатура · ${f.map((v) => v < 0 ? '×' : v).join('   ')}',
            style: TextStyle(color: context.sea),
          ),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Аплікатура')),
              ButtonSegment(value: true, label: Text('Усі ноти')),
            ],
            selected: {all},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => all = s.first),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Column(
                children: [
                  for (int j = 5; j >= 0; j--)
                    SizedBox(
                      height: 37,
                      width: 22,
                      child: Center(
                        child: Text(
                          notes[tuning[j] % 12],
                          style: TextStyle(color: context.soft),
                        ),
                      ),
                    ),
                  const SizedBox(height: 32),
                ],
              ),
              Expanded(
                child: Scrollbar(
                  controller: neck,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: neck,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (int n = 0; n <= 15; n++)
                          Column(
                            children: [
                              for (int j = 5; j >= 0; j--)
                                InkWell(
                                  onTap: () => sound([
                                    tuning[j] + n + capoOf(song.body),
                                  ]),
                                  child: Container(
                                    width: 49,
                                    height: 37,
                                    decoration: BoxDecoration(
                                      color: n == 0
                                          ? ink
                                          : const Color(0xff312c38),
                                      border: Border(
                                        right: BorderSide(
                                          width: n == 0 ? 3 : 1,
                                          color: Colors.white30,
                                        ),
                                      ),
                                    ),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        Container(
                                          height: .7 + (5 - j) * .27,
                                          color: Colors.white38,
                                        ),
                                        if (all
                                            ? c.tones.contains(
                                                (tuning[j] + n) % 12,
                                              )
                                            : f[j] == n)
                                          CircleAvatar(
                                            radius: 14,
                                            backgroundColor:
                                                (tuning[j] + n) % 12 == c.root
                                                ? mint
                                                : accent,
                                            child: Text(
                                              notes[(tuning[j] + n) % 12],
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: ink,
                                              ),
                                            ),
                                          )
                                        else if (!all && n == 0 && f[j] < 0)
                                          const Text(
                                            '×',
                                            style: TextStyle(
                                              color: Colors.white,
                                              backgroundColor: ink,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              SizedBox(
                                height: 32,
                                child: Text(
                                  '$n',
                                  style: TextStyle(
                                    height: 1.8,
                                    color: context.soft,
                                    fontSize: 12,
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
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'М’ятним позначено основний тон. Натисни на струну, щоб почути ноту. Гриф гортай убік.',
            style: TextStyle(color: context.soft, height: 1.45, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget step(
    String label,
    int value,
    int min,
    int max,
    ValueChanged<int> change,
  ) => Container(
    decoration: BoxDecoration(
      color: context.paper,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: value <= min ? null : () => change(value - 1),
          icon: const Icon(Icons.remove, size: 18),
        ),
        Text('$label  ${label == 'Тон' && value > 0 ? '+' : ''}$value'),
        IconButton(
          onPressed: value >= max ? null : () => change(value + 1),
          icon: const Icon(Icons.add, size: 18),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Stack(
      children: [
        AbsorbPointer(
          absorbing: busy,
          child: LayoutBuilder(
            builder: (ctx, box) => studio(ctx, box.maxWidth),
          ),
        ),
        if (busy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x88121119),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    ),
  );
  Widget studio(BuildContext context, double w) {
    if (!ready)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final wide = w >= 900, split = w >= 1100;
    if (songs.isEmpty)
      return Scaffold(
        appBar: AppBar(
          title: const Text('Музична студія'),
          actions: [binButton(), const ThemeButton()],
          leading: IconButton(
            tooltip: 'Творчий простір',
            icon: const OrbitMark(size: 32),
            onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
          ),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              spacing: 8,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.library_music_outlined,
                  color: context.violet,
                  size: 52,
                ),
                const SizedBox(height: 18),
                Text(
                  blocked
                      ? 'Не вдалося прочитати бібліотеку'
                      : 'На пристрої ще немає пісень',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                if (!blocked) ...[
                  if (vault.uid.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => sync(true),
                      icon: const Icon(Icons.sync),
                      label: const Text('Синхронізувати все'),
                    ),
                  if (lib.tracks.any((t) => t.trash))
                    OutlinedButton.icon(
                      onPressed: bin,
                      icon: const Icon(Icons.restore_from_trash_outlined),
                      label: const Text('Кошик'),
                    ),
                  if (lib.drafts.isNotEmpty)
                    TextButton.icon(
                      onPressed: recover,
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Чернетки'),
                    ),
                  if (kIsWeb)
                    FilledButton.icon(
                      onPressed: () => cloud(false),
                      icon: const Icon(Icons.cloud_download_outlined),
                      label: Text(vault.uid.isEmpty ? 'Увійти' : 'Профіль'),
                    ),
                  OutlinedButton.icon(
                    onPressed: addSong,
                    icon: const Icon(Icons.add),
                    label: const Text('Додати пісню'),
                  ),
                  TextButton.icon(
                    onPressed: () => backup(false),
                    icon: const Icon(Icons.file_upload_outlined),
                    label: const Text('Імпортувати файл'),
                  ),
                ] else
                  const Text('Дані збережено без змін. Перезавантаж сторінку.'),
              ],
            ),
          ),
        ),
      );
    final menu = ActionMenu('Керування піснею', [
      (
        id: 0,
        icon: selected.private
            ? Icons.cloud_outlined
            : Icons.cloud_off_outlined,
        label: selected.private
            ? 'Дозволити синхронізацію'
            : 'Не синхронізувати цю пісню',
      ),
      if (selected.history.isNotEmpty)
        (id: 1, icon: Icons.history, label: 'Попередні версії'),
      if (lib.drafts.isNotEmpty)
        (id: 4, icon: Icons.edit_note, label: 'Чернетки'),
      (id: 2, icon: Icons.delete_outline, label: 'У кошик цього пристрою'),
    ], action);
    final status = <Widget>[
      Flexible(
        fit: wide ? FlexFit.loose : FlexFit.tight,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            backgroundColor: context.paper,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: selected.private ? null : () => sync(false),
          icon: Icon(
            selected.issue.isNotEmpty ? Icons.sync_problem : Icons.sync,
            color: selected.issue.isNotEmpty
                ? context.colors.error
                : context.sea,
          ),
          label: Text(stateOf(selected), overflow: TextOverflow.ellipsis),
        ),
      ),

      const SizedBox(width: 8),
    ];
    final list = song.chords;
    final tools = list.isEmpty ? const SizedBox() : lab(list[pos]);
    final header = ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: CustomPaint(
        painter: Dusk(current),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${song.bpm} BPM   /   ${song.meterNumerator}/${song.meterDenominator}   /   ${uniqueChordCountLabel(song.uniqueChordCount)}',
                style: TextStyle(
                  color: accent,
                  fontSize: 11,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                song.title,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: wide ? 38 : 30,
                  fontWeight: FontWeight.w700,
                  shadows: const [Shadow(color: ink, blurRadius: 12)],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                list.isEmpty
                    ? 'Без акордів'
                    : list.map((c) => c.label).toSet().join('   •   '),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  shadows: [Shadow(color: ink, blurRadius: 6)],
                ),
              ),
              if (song.rhythmPattern.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    rhythmLabel(song.rhythmType, song.rhythmPattern),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      shadows: [Shadow(color: ink, blurRadius: 6)],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return Scaffold(
      drawer: wide ? null : Drawer(child: library(true)),
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Container(
                width: 280,
                color: context.paper,
                child: library(false),
              ),
            Expanded(
              child: Listener(
                onPointerDown: (_) {
                  if (autoScroll) stopAutoScroll();
                },
                child: ListView(
                  controller: page,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.all(wide ? 30 : 14),
                  children: [
                    Row(
                      children: [
                        if (!wide)
                          IconButton(
                            tooltip: 'Творчий простір',
                            icon: const OrbitMark(size: 32),
                            onPressed: () => Navigator.of(
                              context,
                            ).popUntil((r) => r.isFirst),
                          ),
                        if (!wide)
                          Builder(
                            builder: (ctx) => IconButton(
                              tooltip: 'Пісенник',
                              icon: const Icon(Icons.menu),
                              onPressed: () => Scaffold.of(ctx).openDrawer(),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            wide ? 'Музична студія' : 'Luna',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 20,
                            ),
                          ),
                        ),
                        if (wide) ...status,
                        if (w < 430)
                          IconButton(
                            tooltip: 'Редагувати текст',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => edit(false),
                          )
                        else
                          TextButton.icon(
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Редагувати'),
                            onPressed: () => edit(false),
                          ),
                        if (wide) ...[
                          const SizedBox(width: 10),
                          binButton(),
                          menu,
                        ],
                        if (!wide) ...[
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            tooltip: 'Додати пісню',
                            onPressed: addSong,
                            icon: const Icon(Icons.add),
                          ),
                        ],
                      ],
                    ),
                    if (!wide) const SizedBox(height: 8),
                    if (!wide) Row(children: [...status, binButton(), menu]),
                    if (blocked)
                      Text(
                        'Локальне сховище недоступне. Збережи копію перед виходом.',
                        style: TextStyle(color: context.colors.error),
                      ),
                    const SizedBox(height: 18),
                    header,
                    const SizedBox(height: 18),
                    if (list.isNotEmpty)
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: loop,
                            icon: Icon(playing ? Icons.stop : Icons.play_arrow),
                            label: Text(playing ? 'Стоп' : 'Грати'),
                          ),
                          IconButton.filledTonal(
                            tooltip: lib.muted
                                ? 'Увімкнути акорди'
                                : 'Заглушити акорди',
                            icon: Icon(
                              lib.muted ? Icons.volume_off : Icons.volume_up,
                            ),
                            onPressed: () async {
                              setState(() => lib.muted = !lib.muted);
                              if (lib.muted) {
                                try {
                                  await player.stop();
                                } catch (_) {}
                              }
                              await save();
                            },
                          ),
                          if (capoOf(song.body) > 0)
                            Chip(label: Text('Капо · ${capoOf(song.body)}')),
                          step('Тон', song.shift, -12, 12, (v) {
                            setState(() => song.shift = v);
                            save();
                          }),
                          step('BPM', song.bpm, 40, 200, (v) {
                            if (playing) loop();
                            setState(() => song.bpm = v);
                            if (metronomeOn) startMetronome();
                            save();
                          }),
                          OutlinedButton.icon(
                            onPressed: editRhythm,
                            icon: const Icon(Icons.tune),
                            label: const Text('Ритм'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: toggleMetronome,
                            icon: Icon(metronomeOn ? Icons.stop : Icons.timer),
                            label: Text(
                              metronomeOn ? 'Стоп метроном' : 'Метроном',
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Зменшити текст',
                          onPressed: textScale <= .75
                              ? null
                              : () => setState(
                                  () => textScale = (textScale - .1)
                                      .clamp(.75, 1.8)
                                      .toDouble(),
                                ),
                          icon: const Icon(Icons.text_decrease),
                        ),
                        Text('${(textScale * 100).round()}%'),
                        IconButton(
                          tooltip: 'Збільшити текст',
                          onPressed: textScale >= 1.8
                              ? null
                              : () => setState(
                                  () => textScale = (textScale + .1)
                                      .clamp(.75, 1.8)
                                      .toDouble(),
                                ),
                          icon: const Icon(Icons.text_increase),
                        ),
                        const SizedBox(width: 8),
                        FilterChip(
                          selected: autoScroll,
                          avatar: const Icon(Icons.vertical_align_bottom),
                          label: Text(
                            autoScroll
                                ? 'Автопрокручування · увімкнено'
                                : 'Автопрокручування',
                          ),
                          onSelected: (_) => toggleAutoScroll(),
                        ),
                      ],
                    ),
                    if (autoScroll)
                      Row(
                        children: [
                          const Text('Швидкість'),
                          Expanded(
                            child: Slider(
                              min: 8,
                              max: 80,
                              divisions: 18,
                              value: scrollSpeed,
                              onChanged: (value) =>
                                  setState(() => scrollSpeed = value),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (split)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: sheet()),
                          const SizedBox(width: 20),
                          SizedBox(width: 410, child: tools),
                        ],
                      )
                    else ...[
                      sheet(),
                      const SizedBox(height: 20),
                      tools,
                    ],
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
