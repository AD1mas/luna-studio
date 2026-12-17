import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'engine.dart';
import 'generator.dart';
import 'renderer.dart';
import 'arrangement.dart';
import 'fretboard.dart';

class MusicWorkspacePage extends StatefulWidget {
  const MusicWorkspacePage({super.key});
  @override
  State<MusicWorkspacePage> createState() => _MusicWorkspacePageState();
}

class _MusicWorkspacePageState extends State<MusicWorkspacePage> {
  final player = AudioPlayer();
  final progression = TextEditingController(text: 'Am F C G');
  int tab = 0, bpm = 92, meter = 4, meterDenominator = 4, root = 9;
  bool playing = false, minorMode = true;
  double volume = .8;
  BackingStyle style = BackingStyle.acoustic;
  BackingTrack? track;
  MusicArrangement? arrangement;
  String? error;
  static const majorScale = [0, 2, 4, 5, 7, 9, 11];
  static const minorScale = [0, 2, 3, 5, 7, 8, 10];
  static const rockScale = [0, 3, 5, 7, 10];
  static const bluesScale = [0, 3, 5, 6, 7, 10];

  List<int> get activeScale {
    if (style == BackingStyle.acoustic || style == BackingStyle.ballad) {
      return minorMode ? minorScale : majorScale;
    }
    if (style == BackingStyle.rock) return rockScale;
    return bluesScale;
  }

  static const chordQualities = <String, String>{
    '': 'Мажор',
    'm': 'Мінор',
    '7': 'Домінантсептакорд',
    'm7': 'Мінорний септакорд',
    'maj7': 'Мажорний септакорд',
    'sus4': 'Sus4',
    'sus2': 'Sus2',
    '5': 'Квінтакорд',
    'dim': 'Зменшений',
    'aug': 'Збільшений',
  };
  static const roots = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];

  @override
  void initState() {
    super.initState();
    player.setVolume(volume);
    player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => playing = false);
    });
  }

  @override
  void dispose() {
    player.dispose();
    progression.dispose();
    super.dispose();
  }

  Future<void> stopPlayback() async {
    await player.stop();
    if (mounted) setState(() => playing = false);
  }

  void invalidateTrack() {
    stopPlayback();
    setState(() {
      track = null;
      arrangement = null;
    });
  }

  List<String> get chordTokens => progression.text
      .replaceAll(',', ' ')
      .replaceAll('|', ' ')
      .split(RegExp(r'\s+'))
      .where((v) => v.isNotEmpty)
      .toList();

  Future<void> chooseChord() async {
    await stopPlayback();
    var selectedRoot = root;
    var selectedQuality = style == BackingStyle.blues
        ? '7'
        : minorMode
        ? 'm'
        : '';
    final chord = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Додати акорд'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: selectedRoot,
                decoration: const InputDecoration(labelText: 'Основна нота'),
                items: List.generate(
                  12,
                  (i) => DropdownMenuItem(value: i, child: Text(roots[i])),
                ),
                onChanged: (v) => refresh(() => selectedRoot = v ?? 0),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedQuality,
                decoration: const InputDecoration(labelText: 'Тип акорду'),
                items: chordQualities.entries
                    .map(
                      (e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                    )
                    .toList(),
                onChanged: (v) => refresh(() => selectedQuality = v ?? ''),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Скасувати'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, '${roots[selectedRoot]}$selectedQuality'),
              child: const Text('Додати'),
            ),
          ],
        ),
      ),
    );
    if (chord == null || !mounted) return;
    final current = progression.text.trim();
    progression.text = current.isEmpty ? chord : '$current $chord';
    invalidateTrack();
  }

  Future<void> updateTrackMix(String trackId, {bool? muted, bool? solo}) async {
    final current = arrangement;
    if (current == null) return;
    await stopPlayback();
    final updatedTracks = current.tracks
        .map((track) {
          if (track.id != trackId) return track;
          return ArrangementTrack(
            id: track.id,
            name: track.name,
            kind: track.kind,
            muted: muted ?? track.muted,
            solo: solo ?? track.solo,
            volume: track.volume,
          );
        })
        .toList(growable: false);
    final updated = current.copyWith(tracks: updatedTracks);
    final rendered = ArrangementPcmRenderer.render(updated);
    if (!mounted) return;
    setState(() {
      arrangement = updated;
      track = rendered;
      playing = false;
    });
  }

  Future<void> generate() async {
    await stopPlayback();
    try {
      final chords = BackingTrackEngine.parseProgression(progression.text);
      final generated = GenrePatternGenerator.generate(
        id: 'backing_preview',
        songId: 'preview',
        name: 'Backing preview',
        chords: chords,
        bpm: bpm,
        beatsPerBar: meter,
        meterDenominator: meterDenominator,
        style: style,
      );
      final result = ArrangementPcmRenderer.render(generated);
      if (mounted) {
        setState(() {
          arrangement = generated;
          track = result;
          error = null;
          playing = false;
        });
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Помилка генерації: $e');
    }
  }

  Future<void> playTone(int midi) async {
    const rate = 22050, frames = 22050;
    final data = ByteData(44 + frames * 2);
    void word(int i, int v) => data.setUint32(i, v, Endian.little);
    void half(int i, int v) => data.setUint16(i, v, Endian.little);
    word(0, 0x46464952);
    word(4, 36 + frames * 2);
    word(8, 0x45564157);
    word(12, 0x20746d66);
    word(16, 16);
    half(20, 1);
    half(22, 1);
    word(24, rate);
    word(28, rate * 2);
    half(32, 2);
    half(34, 16);
    word(36, 0x61746164);
    word(40, frames * 2);
    final hz = 440 * pow(2, (midi - 69) / 12);
    for (var i = 0; i < frames; i++) {
      final t = i / rate, env = min(1.0, t / .01) * min(1.0, (1 - t) / .12);
      final wave = sin(2 * pi * hz * t) + .18 * sin(4 * pi * hz * t);
      data.setInt16(44 + i * 2, (wave * env * 12000).round(), Endian.little);
    }
    await stopPlayback();
    await player.play(
      BytesSource(data.buffer.asUint8List(), mimeType: 'audio/wav'),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Музична майстерня')),
    body: Column(
      children: [
        NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (v) {
            stopPlayback();
            setState(() => tab = v);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.queue_music),
              label: 'Майстерня',
            ),
            NavigationDestination(icon: Icon(Icons.graphic_eq), label: 'Звук'),
          ],
        ),
        Expanded(
          child: IndexedStack(index: tab, children: [backing(), audioCheck()]),
        ),
      ],
    ),
  );

  Widget backing() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text(
        'Генератор backing tracks',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const Text(
        'Введи акорди вручну або додай їх зі списку. Кожен акорд звучить два такти.',
      ),
      const SizedBox(height: 14),
      TextField(
        controller: progression,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(
          labelText: 'Послідовність акордів',
          hintText: 'Am F C G',
        ),
        onChanged: (_) => invalidateTrack(),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final chord in chordTokens)
            InputChip(
              label: Text(chord),
              onDeleted: () {
                final items = chordTokens;
                items.remove(chord);
                progression.text = items.join(' ');
                invalidateTrack();
              },
            ),
          ActionChip(
            avatar: const Icon(Icons.add),
            label: const Text('Обрати акорд'),
            onPressed: chooseChord,
          ),
        ],
      ),
      Row(
        children: [
          const Expanded(child: Text('Темп')),
          Text('$bpm BPM'),
        ],
      ),
      Slider(
        value: bpm.toDouble(),
        min: 40,
        max: 220,
        divisions: 180,
        onChanged: (v) {
          stopPlayback();
          setState(() {
            bpm = v.round();
            track = null;
            arrangement = null;
          });
        },
      ),
      Row(
        children: [
          const Expanded(child: Text('Розмір')),
          DropdownButton<int>(
            value: meter,
            items: const [
              DropdownMenuItem(value: 3, child: Text('3')),
              DropdownMenuItem(value: 4, child: Text('4')),
              DropdownMenuItem(value: 5, child: Text('5')),
              DropdownMenuItem(value: 6, child: Text('6')),
              DropdownMenuItem(value: 7, child: Text('7')),
            ],
            onChanged: (v) {
              stopPlayback();
              setState(() {
                meter = v ?? 4;
                track = null;
                arrangement = null;
              });
            },
          ),
          const SizedBox(width: 12),
          DropdownButton<int>(
            value: meterDenominator,
            items: const [
              DropdownMenuItem(value: 4, child: Text('/4')),
              DropdownMenuItem(value: 8, child: Text('/8')),
            ],
            onChanged: (v) {
              stopPlayback();
              setState(() {
                meterDenominator = v ?? 4;
                track = null;
                arrangement = null;
              });
            },
          ),
        ],
      ),
      DropdownButtonFormField<BackingStyle>(
        initialValue: style,
        decoration: const InputDecoration(labelText: 'Стиль'),
        items: const [
          DropdownMenuItem(
            value: BackingStyle.acoustic,
            child: Text('Акустика'),
          ),
          DropdownMenuItem(value: BackingStyle.rock, child: Text('Рок')),
          DropdownMenuItem(value: BackingStyle.ballad, child: Text('Балада')),
          DropdownMenuItem(value: BackingStyle.blues, child: Text('Блюз')),
        ],
        onChanged: (v) {
          stopPlayback();
          setState(() {
            style = v ?? BackingStyle.acoustic;
            track = null;
          });
        },
      ),
      ...fretboardSection(),
      Row(
        children: [
          const Expanded(child: Text('Гучність')),
          Text('${(volume * 100).round()}%'),
        ],
      ),
      Slider(
        value: volume,
        min: 0,
        max: 1,
        divisions: 20,
        onChanged: (v) {
          setState(() => volume = v);
          player.setVolume(v);
        },
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: generate,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Згенерувати акомпанемент'),
      ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (track != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Готово: ' +
                      track!.duration.inSeconds.toString() +
                      ' с · ' +
                      track!.eventCount.toString() +
                      ' подій',
                ),
                if (arrangement != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Окремі доріжки: ${arrangement!.tracks.map((t) => t.name).join(' · ')}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    '${arrangement!.notes.length} нотних подій · ${arrangement!.meterNumerator}/${arrangement!.meterDenominator}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  for (final trackItem in arrangement!.tracks)
                    Row(
                      children: [
                        Expanded(child: Text(trackItem.name)),
                        IconButton(
                          tooltip: trackItem.muted
                              ? 'Увімкнути доріжку'
                              : 'Заглушити доріжку',
                          onPressed: () => updateTrackMix(
                            trackItem.id,
                            muted: !trackItem.muted,
                          ),
                          icon: Icon(
                            trackItem.muted
                                ? Icons.volume_off
                                : Icons.volume_up,
                          ),
                        ),
                        IconButton(
                          tooltip: trackItem.solo
                              ? 'Вимкнути Solo'
                              : 'Слухати лише цю доріжку',
                          onPressed: () => updateTrackMix(
                            trackItem.id,
                            solo: !trackItem.solo,
                          ),
                          icon: Icon(
                            trackItem.solo
                                ? Icons.headphones
                                : Icons.headphones_outlined,
                            color: trackItem.solo
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                        ),
                      ],
                    ),
                ],
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        if (playing) {
                          await player.pause();
                        } else if (player.state == PlayerState.paused) {
                          await player.resume();
                        } else {
                          await player.play(
                            BytesSource(track!.wav, mimeType: 'audio/wav'),
                          );
                        }
                        if (mounted) setState(() => playing = !playing);
                      },
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      label: Text(playing ? 'Пауза' : 'Слухати'),
                    ),
                    IconButton(
                      onPressed: () async {
                        await player.stop();
                        if (mounted) setState(() => playing = false);
                      },
                      icon: const Icon(Icons.stop),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      Text(
        'Генератор спочатку створює окремі MIDI-події на спільній шкалі часу (бас, гармонія, мелодія, перкусія), а потім формує синхронізоване прев’ю. Це поки offline-прев’ю, не realtime-аудіобекенд.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );

  List<Widget> fretboardSection() => [
    const SizedBox(height: 24),
    Text(
      'Гриф у вибраній тональності',
      style: Theme.of(context).textTheme.titleLarge,
    ),
    const Text(
      'Тоніка й жанр визначають підсвічування. Сірі ноти лежать поза вибраною гамою.',
    ),
    DropdownButtonFormField<int>(
      initialValue: root,
      decoration: const InputDecoration(labelText: 'Тоніка'),
      items: List.generate(
        12,
        (i) => DropdownMenuItem(value: i, child: Text(roots[i])),
      ),
      onChanged: (v) {
        stopPlayback();
        setState(() => root = v ?? 9);
      },
    ),
    if (style == BackingStyle.acoustic || style == BackingStyle.ballad)
      DropdownButtonFormField<bool>(
        initialValue: minorMode,
        decoration: const InputDecoration(labelText: 'Лад'),
        items: const [
          DropdownMenuItem(value: false, child: Text('Мажор')),
          DropdownMenuItem(value: true, child: Text('Мінор')),
        ],
        onChanged: (v) {
          stopPlayback();
          setState(() => minorMode = v ?? true);
        },
      ),
    const SizedBox(height: 12),
    Text(
      'Характер: ${style.name == 'blues'
          ? 'Блюз'
          : style.name == 'rock'
          ? 'Рок'
          : style.name == 'ballad'
          ? 'Балада'
          : 'Акустика'}',
    ),
    const SizedBox(height: 12),
    FretboardView(
      frets: 17,
      cellWidth: 52,
      cellHeight: 46,
      showAllNotes: false,
      showMutedNotes: true,
      highlightPitchClasses: {
        for (final interval in activeScale) (root + interval) % 12,
      },
      rootPitchClass: root,
      onNoteTap: playTone,
    ),
  ];

  Widget audioCheck() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Перевірка звуку', style: Theme.of(context).textTheme.headlineSmall),
      const Text(
        'Синтез використовує плавну атаку й загасання; рівень міксу обмежується до піку без кліпінгу.',
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          const Expanded(child: Text('Гучність')),
          Text('${(volume * 100).round()}%'),
        ],
      ),
      Slider(
        value: volume,
        min: 0,
        max: 1,
        divisions: 20,
        onChanged: (v) {
          setState(() => volume = v);
          player.setVolume(v);
        },
      ),
      FilledButton.icon(
        onPressed: () => playTone(69),
        icon: const Icon(Icons.hearing),
        label: const Text('Тестова нота A4 · 440 Hz'),
      ),
      const SizedBox(height: 12),
      Text(
        'Перевір на слух тріск на початку й кінці звуку, різкі клацання та перевантаження. Це ручний тест, не автоматична діагностика пристрою.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}
