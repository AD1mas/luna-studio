import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'music.dart';
import 'book.dart';
import 'cloud.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'art.dart';
import 'editor.dart';
import 'space.dart';

void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Luna Studio',
    theme: ThemeData(brightness: Brightness.dark, fontFamily: 'OpenSans')
        .copyWith(
          scaffoldBackgroundColor: ink,
          colorScheme: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
            surface: panel,
          ),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
        ),
    home: const Space(),
    routes: {
      '/music': (ctx) =>
          Studio(copy: ModalRoute.of(ctx)?.settings.arguments as List<Song>?),
      for (final entry in sections.entries)
        '/${entry.key}': (_) => Notebook(entry.key),
    },
  ),
);

class Studio extends StatefulWidget {
  final List<Song>? copy;
  const Studio({this.copy, super.key});
  @override
  State<Studio> createState() => _StudioState();
}

class _StudioState extends State<Studio> {
  final player = AudioPlayer(),
      page = ScrollController(),
      neck = ScrollController();
  final cache = <String, Uint8List>{};
  final db = SharedPreferencesAsync();
  List<Song> songs = [];
  int current = 0, pos = 0;
  bool playing = false, all = false, ready = false, blocked = false;
  Timer? timer;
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
    load();
  }

  Future<void> load() async {
    try {
      final raw = await db.getString('luna1');
      songs = deviceSongs(raw);
    } catch (_) {
      songs = [];
      blocked = true;
    }
    if (!mounted) return;
    if (widget.copy != null) await takeCopy(widget.copy!);
    if (mounted) setState(() => ready = true);
  }

  Future<void> save() async {
    if (blocked) return;
    try {
      await db.setString('luna1', pack(songs));
    } catch (_) {
      if (mounted) setState(() => blocked = true);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    player.dispose();
    page.dispose();
    neck.dispose();
    super.dispose();
  }

  void reset() {
    timer?.cancel();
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

  void hit(int i) {
    final f = song.chords[i].shape;
    setState(() => pos = i);
    sound([
      for (int j = 0; j < 6; j++)
        if (f[j] >= 0) tuning[j] + f[j],
    ]);
    if (neck.hasClients) {
      final offset =
          (f.where((v) => v >= 0).reduce((a, b) => a < b ? a : b) - 1) * 49.0;
      neck.jumpTo(offset.clamp(0.0, neck.position.maxScrollExtent));
    }
  }

  void loop() {
    timer?.cancel();
    setState(() => playing = !playing);
    if (!playing) {
      player.stop();
      return;
    }
    hit(pos);
    timer = Timer.periodic(
      Duration(milliseconds: (240000 / song.bpm).round()),
      (_) => hit((pos + 1) % song.chords.length),
    );
  }

  Future<void> edit(bool fresh) async {
    if (playing) loop();
    final result = await Navigator.push<Song>(
      context,
      MaterialPageRoute(
        builder: (_) => Editor(fresh ? Song('', '', '') : song),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      reset();
      if (fresh) {
        songs.add(result);
        current = songs.length - 1;
      } else {
        songs[current] = result;
      }
    });
    save();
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
          allowedExtensions: ['json'],
        );
        if (file == null) return;
        final more = unpack(utf8.decode(file.files.single.bytes!));
        if (!mounted) return;
        final seen = songs.map(jsonEncode).toSet();
        more.removeWhere((s) => !seen.add(jsonEncode(s)));
        if (more.isNotEmpty) {
          setState(() {
            reset();
            current = songs.length;
            songs.addAll(more);
          });
          save();
        }
        info('Додано пісень: ${more.length}');
      }
    } catch (_) {
      info('Перевір доступ до файлів та формат копії Luna');
    }
  }

  Future<void> cloud(bool drawer) async {
    if (drawer) Navigator.pop(context);
    if (playing) loop();
    final copy = await Navigator.push<List<Song>>(
      context,
      MaterialPageRoute(builder: (_) => CloudPage(songs.isEmpty ? null : song)),
    );
    if (!mounted || copy == null) return;
    await takeCopy(copy);
  }

  Future<void> takeCopy(List<Song> copies) async {
    if (copies.isEmpty) return;
    final added = addCopies(songs, copies);
    setState(() {
      reset();
      current = songs.indexWhere(
        (s) => jsonEncode(s) == jsonEncode(copies.first),
      );
    });
    if (added > 0) await save();
    info(
      blocked
          ? 'Не вдалося записати на пристрій. Експортуй пісні перед виходом.'
          : added == 0
          ? 'Такі копії вже є на пристрої.'
          : 'Додано на пристрій: $added. Локальні зміни збережуться окремо.',
    );
  }

  Widget library(bool drawer) => SafeArea(
    child: Column(
      children: [
        const SizedBox(height: 24),
        const Row(
          children: [
            SizedBox(width: 24),
            Icon(Icons.nights_stay_rounded, color: accent, size: 31),
            SizedBox(width: 10),
            Text(
              'Luna',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
            Spacer(),
            Icon(Icons.devices_outlined, color: muted),
            SizedBox(width: 20),
          ],
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                if (drawer) Navigator.pop(context);
                edit(true);
              },
              icon: const Icon(Icons.add),
              label: const Text('Нова пісня'),
            ),
          ),
        ),
        if (kIsWeb)
          ListTile(
            leading: const Icon(Icons.cloud_outlined, color: mint),
            title: const Text('Моя хмара'),
            onTap: () => cloud(drawer),
          ),
        const ListTile(
          title: Text(
            'ЛОКАЛЬНІ ПІСНІ',
            style: TextStyle(letterSpacing: 2, fontSize: 12, color: muted),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: songs.length,
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                selected: current == i,
                selectedTileColor: accent.withAlpha(27),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CustomPaint(
                    size: const Size.square(42),
                    painter: Dusk(i),
                  ),
                ),
                title: Text(
                  songs[i].title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${songs[i].bpm} BPM',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
                onTap: () {
                  setState(() {
                    reset();
                    current = i;
                  });
                  if (drawer) Navigator.pop(context);
                },
              ),
            ),
          ),
        ),
        const Divider(),
        PopupMenuButton<int>(
          tooltip: 'Імпорт та експорт',
          onSelected: (i) => backup(i != 2, single: i == 0),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 0, child: Text('Пісня без нотаток')),
            PopupMenuItem(value: 1, child: Text('Усі пісні з нотатками')),
            PopupMenuItem(value: 2, child: Text('Імпортувати JSON')),
          ],
          child: const ListTile(
            leading: Icon(Icons.folder_outlined),
            title: Text('Файли'),
            trailing: Icon(Icons.more_horiz),
          ),
        ),
        const SizedBox(height: 14),
      ],
    ),
  );
  Widget sheet() {
    int ix = 0;
    final lines = <Widget>[];
    for (final line in song.body.split('\n')) {
      if (line.startsWith('# ')) {
        lines.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Text(
              line.substring(2).toUpperCase(),
              style: const TextStyle(
                color: muted,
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
                                color: i == pos ? accent : accent.withAlpha(20),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                chord!,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: i == pos ? ink : accent,
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                if (parts[k].isNotEmpty || k < parts.length - 1)
                  Text(
                    parts[k] + (k < parts.length - 1 ? ' ' : ''),
                    style: const TextStyle(fontSize: 18, height: 1.6),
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
            decoration: const BoxDecoration(
              border: Border(left: BorderSide(color: mint, width: 2)),
            ),
            child: Text(
              song.memo,
              style: const TextStyle(color: muted, height: 1.5),
            ),
          ),
      ],
    );
  }

  Widget lab(Chord c) {
    final f = c.shape;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.graphic_eq, color: mint),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Гітарна лабораторія',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                ),
              ),
              IconButton(
                tooltip: 'Зіграти',
                onPressed: () => hit(pos),
                icon: const Icon(Icons.volume_up_outlined),
              ),
            ],
          ),
          const Divider(height: 28),
          Row(
            children: [
              Text(
                c.label,
                style: const TextStyle(
                  fontSize: 32,
                  color: accent,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 16),
              Text(
                c.tones.map((v) => notes[v]).join('   ·   '),
                style: const TextStyle(color: muted),
              ),
              const Spacer(),
            ],
          ),
          Text(
            '6 до 1    ${f.map((v) => v < 0 ? '×' : v).join('   ')}',
            style: const TextStyle(color: mint),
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
                          style: const TextStyle(color: muted),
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
                        for (int n = 0; n <= 12; n++)
                          Column(
                            children: [
                              for (int j = 5; j >= 0; j--)
                                InkWell(
                                  onTap: () => sound([tuning[j] + n]),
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
                                  style: const TextStyle(
                                    height: 1.8,
                                    color: muted,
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
          const Text(
            'М’ятним позначено основний тон. Натисни на струну, щоб почути ноту. Гриф гортай убік.',
            style: TextStyle(color: muted, height: 1.45, fontSize: 13),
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
      color: panel,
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
  Widget build(BuildContext context) {
    if (!ready)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final w = MediaQuery.sizeOf(context).width,
        wide = w >= 900,
        split = w >= 1100;
    if (songs.isEmpty)
      return Scaffold(
        appBar: AppBar(
          title: const Text('Музична студія'),
          leading: IconButton(
            icon: const Icon(Icons.grid_view),
            onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
          ),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.library_music_outlined,
                  color: accent,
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
                  if (kIsWeb)
                    FilledButton.icon(
                      onPressed: () => cloud(false),
                      icon: const Icon(Icons.cloud_download_outlined),
                      label: const Text('Відкрити мою хмару'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => edit(true),
                    icon: const Icon(Icons.add),
                    label: const Text('Нова пісня'),
                  ),
                  TextButton(
                    onPressed: () => backup(false),
                    child: const Text('Імпортувати JSON'),
                  ),
                ] else
                  const Text('Дані збережено без змін. Перезавантаж сторінку.'),
              ],
            ),
          ),
        ),
      );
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
              const Text(
                'НА ЦЬОМУ ПРИСТРОЇ',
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
                  fontSize: 16,
                  shadows: [Shadow(color: ink, blurRadius: 6)],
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
                width: 264,
                color: const Color(0xff191823),
                child: library(false),
              ),
            Expanded(
              child: ListView(
                controller: page,
                padding: EdgeInsets.all(wide ? 30 : 14),
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Творчий простір',
                        icon: const Icon(Icons.grid_view_rounded),
                        onPressed: () =>
                            Navigator.of(context).popUntil((r) => r.isFirst),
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
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: Text(w < 405 ? 'Текст' : 'Редагувати'),
                        onPressed: () => edit(false),
                      ),
                      if (!wide)
                        IconButton(
                          tooltip: 'Нова пісня',
                          onPressed: () => edit(true),
                          icon: const Icon(Icons.add),
                        ),
                    ],
                  ),
                  if (blocked)
                    const Text(
                      'Локальне сховище недоступне. Збережи копію перед виходом.',
                      style: TextStyle(color: Colors.orange),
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
                        step('Тон', song.shift, -12, 12, (v) {
                          setState(() => song.shift = v);
                          save();
                        }),
                        step('BPM', song.bpm, 40, 200, (v) {
                          if (playing) loop();
                          setState(() => song.bpm = v);
                          save();
                        }),
                      ],
                    ),
                  const SizedBox(height: 22),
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
          ],
        ),
      ),
    );
  }
}
