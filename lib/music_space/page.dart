import 'dart:async';

import 'package:flutter/gestures.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:soundfont_kit/soundfont_kit.dart' show Preset;

import '../music/music.dart';
import 'arrangement.dart';
import 'audio_backend.dart';
import 'arrangement_store.dart';
import 'engine.dart';
import 'fretboard.dart';
import 'generator.dart';

class MusicWorkspacePage extends StatefulWidget {
  const MusicWorkspacePage({super.key});

  @override
  State<MusicWorkspacePage> createState() => _MusicWorkspacePageState();
}

class _MusicWorkspacePageState extends State<MusicWorkspacePage> {
  final progression = TextEditingController(text: 'Am F C G');
  final workspaceFretboardScroll = ScrollController();
  late final ArrangementAudioBackend audio;
  final ArrangementStore arrangementStore = ArrangementStore();
  List<MusicArrangement> savedArrangements = [];
  bool loadingSavedArrangements = false;
  Timer? _positionTimer;

  int bpm = 92;
  int meter = 4;
  int meterDenominator = 4;
  int barsPerChord = 2;
  int root = 9;
  int resumeTick = 0;
  int playheadTick = 0;
  final ValueNotifier<int> _playheadPosition = ValueNotifier<int>(0);
  bool playing = false;
  bool looping = true;
  bool minorMode = true;
  bool automaticKey = true;
  bool chordsConfirmed = false;
  bool arrangementDirty = true;
  double fretboardZoom = 1;
  List<KeyCandidate> keyCandidates = [];
  bool showScaleOnly = false;
  bool showChordShape = false;
  int selectedChordIndex = 0;
  bool generating = false;
  bool loadingSoundFont = false;
  String? soundFontFilename;
  final Map<String, Preset?> selectedPresets = {};
  double volume = .8;
  BackingStyle style = BackingStyle.acoustic;
  MusicalScale scale = MusicalScale.naturalMinor;
  MusicArrangement? arrangement;
  String? error;

  final Map<String, bool> muted = {
    'percussion': false,
    'bass': false,
    'harmony': false,
    'melody': false,
  };
  final Map<String, bool> solo = {
    'percussion': false,
    'bass': false,
    'harmony': false,
    'melody': false,
  };
  final Map<String, double> trackVolumes = {
    'percussion': .8,
    'bass': .85,
    'harmony': .7,
    'melody': .55,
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

  static const chordQualities = <String, String>{
    '': 'Мажор',
    'm': 'Мінор',
    '7': '7',
    'm7': 'm7',
    'maj7': 'maj7',
    'sus4': 'sus4',
    'sus2': 'sus2',
    '5': 'Power chord',
    '6': '6',
    'm6': 'm6',
    'add9': 'add9',
    'madd9': 'madd9',
    '9': '9',
    'm9': 'm9',
    'maj9': 'maj9',
    '11': '11',
    '13': '13',
    'dim': 'dim',
    'dim7': 'dim7',
    'aug': 'aug',
    'm7b5': 'm7♭5',
    '7sus4': '7sus4',
    '7#9': '7#9',
  };

  static const defaultTracks = <ArrangementTrack>[
    ArrangementTrack(
      id: 'percussion',
      name: 'Ударні',
      kind: ArrangementTrackKind.percussion,
    ),
    ArrangementTrack(id: 'bass', name: 'Бас', kind: ArrangementTrackKind.bass),
    ArrangementTrack(
      id: 'harmony',
      name: 'Гармонія',
      kind: ArrangementTrackKind.chords,
    ),
    ArrangementTrack(
      id: 'melody',
      name: 'Мелодія',
      kind: ArrangementTrackKind.melody,
    ),
  ];

  @override
  void initState() {
    super.initState();
    audio = ArrangementAudioBackend();
    unawaited(_loadSavedArrangements());
    unawaited(audio.setMasterVolume(volume));
    _positionTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final current = arrangement;
      if (!mounted || !playing || current == null) return;
      final position = audio.positionTick;
      if (!audio.isPlaying) {
        setState(() {
          playing = false;
          resumeTick = current.loopStartTick;
          playheadTick = current.loopEndTick;
        });
        _playheadPosition.value = current.loopEndTick;
      } else if (position != playheadTick) {
        playheadTick = position;
        _playheadPosition.value = position;
      }
    });
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    unawaited(audio.dispose());
    progression.dispose();
    workspaceFretboardScroll.dispose();
    _playheadPosition.dispose();
    super.dispose();
  }

  Future<void> _loadSavedArrangements() async {
    if (mounted) setState(() => loadingSavedArrangements = true);
    try {
      final saved = await arrangementStore.loadAll();
      if (mounted) setState(() => savedArrangements = saved);
    } catch (exception) {
      if (mounted) {
        setState(
          () => error = 'Не вдалося відкрити збережені бекінги: $exception',
        );
      }
    } finally {
      if (mounted) setState(() => loadingSavedArrangements = false);
    }
  }

  Future<void> _saveCurrentArrangement() async {
    final current = arrangement;
    if (current == null) return;
    final controller = TextEditingController(text: current.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Зберегти бекінг'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Назва'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Зберегти'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final saved = current.copyWith(name: name);
      await arrangementStore.save(saved);
      if (!mounted) return;
      setState(() {
        arrangement = saved;
        savedArrangements = [
          saved,
          ...savedArrangements.where((item) => item.id != saved.id),
        ];
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Послідовність бекінгу збережено.')),
      );
    } catch (exception) {
      if (mounted) setState(() => error = 'Не вдалося зберегти: $exception');
    }
  }

  void _restoreArrangement(MusicArrangement saved) {
    unawaited(stopPlayback());
    final chordText = saved.sourceChords.join(' ');
    progression.text = chordText;
    final styleName = saved.generatorStyle;
    final matchingStyles = BackingStyle.values
        .where((value) => value.name == styleName)
        .toList(growable: false);
    setState(() {
      arrangement = saved;
      arrangementDirty = false;
      chordsConfirmed = true;
      bpm = saved.bpm;
      meter = saved.meterNumerator;
      meterDenominator = saved.meterDenominator;
      barsPerChord = saved.barsPerChord.clamp(1, 8).toInt();
      if (saved.keyRoot != null) root = saved.keyRoot!;
      if (saved.keyMode != null) {
        minorMode = saved.keyMode == MusicalMode.minor;
        scale = minorMode ? MusicalScale.naturalMinor : MusicalScale.major;
      }
      if (matchingStyles.isNotEmpty) style = matchingStyles.first;
      for (final track in saved.tracks) {
        muted[track.id] = track.muted;
        solo[track.id] = track.solo;
        trackVolumes[track.id] = track.volume;
      }
      resumeTick = saved.loopStartTick;
      playheadTick = saved.loopStartTick;
      _playheadPosition.value = saved.loopStartTick;
      playing = false;
      error = null;
    });
  }

  Future<void> _deleteSavedArrangement(MusicArrangement saved) async {
    await arrangementStore.delete(saved.id);
    if (!mounted) return;
    setState(() {
      savedArrangements.removeWhere((item) => item.id == saved.id);
    });
  }

  Future<void> _copyArrangementSequence() async {
    final current = arrangement;
    if (current == null) return;
    await Clipboard.setData(
      ClipboardData(text: ArrangementSequenceCodec.encode(current)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('JSON-послідовність скопійовано.')),
    );
  }

  Future<void> _importArrangementSequence() async {
    final controller = TextEditingController();
    final source = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Імпорт послідовності'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: controller,
            minLines: 5,
            maxLines: 12,
            decoration: const InputDecoration(
              hintText: 'Встав сюди JSON послідовності Luma',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Імпортувати'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (source == null || source.trim().isEmpty || !mounted) return;
    try {
      final imported = ArrangementSequenceCodec.decode(source);
      await stopPlayback();
      if (!mounted) return;
      _restoreArrangement(imported);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Послідовність імпортовано.')),
      );
    } catch (exception) {
      if (mounted) {
        setState(
          () => error = 'Не вдалося імпортувати послідовність: $exception',
        );
      }
    }
  }

  void _updateDetectedKey() {
    if (!automaticKey) return;
    try {
      final chords = BackingTrackEngine.parseProgression(progression.text);
      final candidates = MusicalKeyDetector.detectChords(chords);
      if (!mounted) return;
      setState(() {
        keyCandidates = candidates;
        if (candidates.isNotEmpty) {
          final key = candidates.first;
          root = key.root;
          minorMode = key.mode == MusicalMode.minor;
          scale = minorMode ? MusicalScale.naturalMinor : MusicalScale.major;
        }
      });
    } on FormatException {
      if (mounted) setState(() => keyCandidates = []);
    }
  }

  List<String> get chordTokens => progression.text
      .replaceAll(',', ' ')
      .replaceAll('|', ' ')
      .split(RegExp(r'\s+'))
      .where((value) => value.isNotEmpty)
      .toList(growable: false);

  List<ArrangementTrack> _applyMix([List<ArrangementTrack>? source]) {
    return (source ?? arrangement?.tracks ?? defaultTracks)
        .map(
          (track) => ArrangementTrack(
            id: track.id,
            name: track.name,
            kind: track.kind,
            muted: muted[track.id] ?? track.muted,
            solo: solo[track.id] ?? track.solo,
            volume: trackVolumes[track.id] ?? track.volume,
          ),
        )
        .toList(growable: false);
  }

  void invalidateArrangement() {
    if (arrangementDirty) return;
    arrangementDirty = true;
    unawaited(audio.stop());
    if (!mounted) return;
    setState(() {
      playing = false;
      resumeTick = audio.positionTick;
    });
  }

  void _markChordsDirty() {
    final needsRefresh = chordsConfirmed || !arrangementDirty || error != null;
    chordsConfirmed = false;
    if (needsRefresh) {
      error = null;
      invalidateArrangement();
      if (mounted) setState(() {});
    }
  }

  void confirmChords() {
    if (playing) unawaited(stopPlayback());
    try {
      final chords = BackingTrackEngine.parseProgression(progression.text);
      final candidates = MusicalKeyDetector.detectChords(chords);
      final best = candidates.isEmpty ? null : candidates.first;
      setState(() {
        chordsConfirmed = true;
        arrangementDirty = true;
        keyCandidates = candidates;
        selectedChordIndex = selectedChordIndex
            .clamp(0, chords.length - 1)
            .toInt();
        error = null;
        if (automaticKey && best != null) {
          root = best.root;
          minorMode = best.mode == MusicalMode.minor;
          scale = minorMode ? MusicalScale.naturalMinor : MusicalScale.major;
        }
      });
    } on FormatException catch (exception) {
      setState(() {
        chordsConfirmed = false;
        error = exception.message;
      });
    }
  }

  void _moveChord(int index, int offset) {
    final tokens = chordTokens.toList();
    final destination = index + offset;
    if (destination < 0 || destination >= tokens.length) return;
    final chord = tokens.removeAt(index);
    tokens.insert(destination, chord);
    progression.text = tokens.join(' ');
    progression.selection = TextSelection.collapsed(
      offset: progression.text.length,
    );
    setState(() {
      selectedChordIndex = destination;
      chordsConfirmed = false;
    });
    invalidateArrangement();
  }

  Future<void> stopPlayback() async {
    await audio.stop();
    if (!mounted) return;
    setState(() {
      playing = false;
      resumeTick = arrangement?.loopStartTick ?? 0;
      playheadTick = resumeTick;
      _playheadPosition.value = resumeTick;
    });
  }

  List<String> get diatonicChords {
    final intervals = minorMode
        ? const [0, 2, 3, 5, 7, 8, 10]
        : const [0, 2, 4, 5, 7, 9, 11];
    final qualities = minorMode
        ? const ['m', 'dim', '', 'm', 'm', '', '']
        : const ['', 'm', 'm', '', '', 'm', 'dim'];
    return List.generate(
      intervals.length,
      (index) => '${roots[(root + intervals[index]) % 12]}${qualities[index]}',
    );
  }

  // Kept for a future guided-learning chord picker; not exposed in the backing workspace.
  // ignore: unused_element
  void _appendChordToken(String chord) {
    final current = progression.text.trim();
    progression.text = current.isEmpty ? chord : '$current $chord';
    _updateDetectedKey();
    invalidateArrangement();
  }

  Future<void> chooseChord({int? replaceIndex}) async {
    await stopPlayback();
    if (!mounted) return;
    var selectedRoot = root;
    var selectedQuality = style == BackingStyle.blues
        ? '7'
        : minorMode
        ? 'm'
        : '';
    if (replaceIndex != null &&
        replaceIndex >= 0 &&
        replaceIndex < chordTokens.length) {
      final token = chordTokens[replaceIndex];
      final matchingRoots =
          roots.where((value) => token.startsWith(value)).toList()
            ..sort((a, b) => b.length.compareTo(a.length));
      if (matchingRoots.isNotEmpty) {
        final matchingRoot = matchingRoots.first;
        selectedRoot = roots.indexOf(matchingRoot);
        final suffix = token.substring(matchingRoot.length);
        if (chordQualities.containsKey(suffix)) selectedQuality = suffix;
      }
    }
    final chord = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(replaceIndex == null ? 'Додати акорд' : 'Змінити акорд'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: selectedRoot,
                decoration: const InputDecoration(labelText: 'Основна нота'),
                items: List.generate(
                  12,
                  (index) =>
                      DropdownMenuItem(value: index, child: Text(roots[index])),
                ),
                onChanged: (value) => refresh(() => selectedRoot = value ?? 0),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedQuality,
                decoration: const InputDecoration(labelText: 'Тип акорду'),
                items: chordQualities.entries
                    .map(
                      (entry) => DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                    )
                    .toList(),
                onChanged: (value) =>
                    refresh(() => selectedQuality = value ?? ''),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Скасувати'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                '${roots[selectedRoot]}$selectedQuality',
              ),
              child: Text(replaceIndex == null ? 'Додати' : 'Замінити'),
            ),
          ],
        ),
      ),
    );
    if (chord == null || !mounted) return;
    final tokens = chordTokens.toList();
    if (replaceIndex != null && replaceIndex < tokens.length) {
      tokens[replaceIndex] = chord;
    } else {
      tokens.add(chord);
    }
    progression.text = tokens.join(' ');
    setState(() {
      chordsConfirmed = false;
      error = null;
    });
    invalidateArrangement();
  }

  Future<void> generate() async {
    if (!chordsConfirmed) {
      if (mounted)
        setState(() => error = 'Спочатку підтвердь послідовність акордів.');
      return;
    }
    await stopPlayback();
    if (!mounted) return;
    setState(() {
      generating = true;
      error = null;
    });
    try {
      final chords = BackingTrackEngine.parseProgression(progression.text);
      final detected = keyCandidates;
      final detectedKey = detected.isEmpty ? null : detected.first;
      final activeRoot = automaticKey && detectedKey != null
          ? detectedKey.root
          : root;
      final activeMode = automaticKey && detectedKey != null
          ? detectedKey.mode
          : minorMode
          ? MusicalMode.minor
          : MusicalMode.major;
      final generated = GenrePatternGenerator.generate(
        id: 'backing_${DateTime.now().microsecondsSinceEpoch}',
        songId: 'preview',
        name: 'Backing track',
        chords: chords,
        bpm: bpm,
        beatsPerBar: meter,
        meterDenominator: meterDenominator,
        barsPerChord: barsPerChord,
        style: style,
        keyRoot: activeRoot,
        keyMode: activeMode,
      );
      final mixed = generated.copyWith(tracks: _applyMix(generated.tracks));
      if (!mounted) return;
      setState(() {
        arrangement = mixed;
        arrangementDirty = false;
        keyCandidates = detected;
        if (automaticKey && detectedKey != null) {
          root = activeRoot;
          minorMode = activeMode == MusicalMode.minor;
          scale = minorMode ? MusicalScale.naturalMinor : MusicalScale.major;
        }
        generating = false;
        resumeTick = mixed.loopStartTick;
        playheadTick = mixed.loopStartTick;
        _playheadPosition.value = mixed.loopStartTick;
      });
    } on FormatException catch (exception) {
      if (mounted) {
        setState(() {
          error = exception.message;
          generating = false;
        });
      }
    } catch (exception) {
      if (mounted) {
        setState(() {
          error = 'Не вдалося створити бекінг: $exception';
          generating = false;
        });
      }
    }
  }

  String _midiName(int midi) {
    const names = [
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
    return '${names[midi % 12]}${midi ~/ 12 - 1}';
  }

  Future<void> _editArrangementNote([ArrangementNote? existing]) async {
    final current = arrangement;
    if (current == null || current.tracks.isEmpty) return;
    final midiController = TextEditingController(
      text: (existing?.midi ?? 60).toString(),
    );
    final startController = TextEditingController(
      text: (existing?.startTick ?? current.loopStartTick).toString(),
    );
    final durationController = TextEditingController(
      text: (existing?.durationTicks ?? 480).toString(),
    );
    final velocityController = TextEditingController(
      text: (existing?.velocity ?? .75).toStringAsFixed(2),
    );
    var selectedTrack = existing?.trackId ?? current.tracks.first.id;
    final edited = await showDialog<ArrangementNote>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(
            existing == null ? 'Додати музичну подію' : 'Редагувати подію',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedTrack,
                  decoration: const InputDecoration(labelText: 'Доріжка'),
                  items: current.tracks
                      .map(
                        (track) => DropdownMenuItem(
                          value: track.id,
                          child: Text(track.name),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      refresh(() => selectedTrack = value ?? selectedTrack),
                ),
                TextField(
                  controller: midiController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'MIDI нота (0–127)',
                  ),
                ),
                TextField(
                  controller: startController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Початок у тіках',
                  ),
                ),
                TextField(
                  controller: durationController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Тривалість у тіках',
                  ),
                ),
                TextField(
                  controller: velocityController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Velocity (0–1)',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Час зберігається в музичних тіках, а не в секундах — зміна BPM не зсуває ноти.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Скасувати'),
            ),
            FilledButton(
              onPressed: () {
                final midi = int.tryParse(midiController.text);
                final start = int.tryParse(startController.text);
                final duration = int.tryParse(durationController.text);
                final velocity = double.tryParse(
                  velocityController.text.replaceAll(',', '.'),
                );
                if (midi == null ||
                    start == null ||
                    duration == null ||
                    velocity == null ||
                    midi < 0 ||
                    midi > 127 ||
                    start < current.loopStartTick ||
                    duration < 1 ||
                    start + duration > current.loopEndTick ||
                    !velocity.isFinite ||
                    velocity < 0 ||
                    velocity > 1) {
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  ArrangementNote(
                    id:
                        existing?.id ??
                        'manual_${DateTime.now().microsecondsSinceEpoch}',
                    trackId: selectedTrack,
                    startTick: start,
                    durationTicks: duration,
                    midi: midi,
                    velocity: velocity,
                  ),
                );
              },
              child: const Text('Застосувати'),
            ),
          ],
        ),
      ),
    );
    midiController.dispose();
    startController.dispose();
    durationController.dispose();
    velocityController.dispose();
    if (edited == null || !mounted) return;
    final notes =
        [...current.notes.where((note) => note.id != edited.id), edited]
          ..sort((a, b) {
            final byTick = a.startTick.compareTo(b.startTick);
            return byTick != 0 ? byTick : a.trackId.compareTo(b.trackId);
          });
    final updated = current.copyWith(notes: notes);
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => arrangement = updated);
    if (wasPlaying) {
      await _restartPlayback(
        updated: updated,
        fromTick: position,
        useLoop: looping,
      );
    }
  }

  Future<void> _deleteArrangementNote(ArrangementNote note) async {
    final current = arrangement;
    if (current == null) return;
    final updated = current.copyWith(
      notes: current.notes.where((item) => item.id != note.id).toList(),
    );
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => arrangement = updated);
    if (wasPlaying) {
      await _restartPlayback(
        updated: updated,
        fromTick: position,
        useLoop: looping,
      );
    }
  }

  Future<void> _restartPlayback({
    required MusicArrangement updated,
    required int fromTick,
    required bool useLoop,
  }) async {
    if (!mounted) return;
    setState(() {
      playing = false;
      resumeTick = fromTick;
      playheadTick = fromTick;
      _playheadPosition.value = fromTick;
    });
    try {
      await audio.start(
        updated,
        looping: useLoop,
        fromTick: fromTick,
        masterVolume: volume,
      );
      if (mounted) setState(() => playing = audio.isPlaying);
    } catch (exception) {
      if (mounted) {
        setState(() {
          playing = false;
          error = 'Помилка аудіорушія: $exception';
        });
      }
    }
  }

  Future<void> togglePlayback() async {
    final current = arrangement;
    if (current == null || arrangementDirty) return;
    if (playing) {
      final position = await audio.pause();
      if (!mounted) return;
      setState(() {
        playing = false;
        resumeTick = position;
        playheadTick = position;
        _playheadPosition.value = position;
      });
      return;
    }
    try {
      final startTick = resumeTick >= current.loopEndTick
          ? current.loopStartTick
          : resumeTick;
      await audio.start(
        current,
        looping: looping,
        fromTick: startTick,
        masterVolume: volume,
      );
      if (mounted) setState(() => playing = audio.isPlaying);
    } catch (exception) {
      if (mounted) {
        setState(() => error = 'Помилка аудіорушія: $exception');
      }
    }
  }

  Future<void> updateTrackMix(
    String trackId, {
    bool? mute,
    bool? isSolo,
  }) async {
    final current = arrangement;
    muted[trackId] = mute ?? muted[trackId] ?? false;
    solo[trackId] = isSolo ?? solo[trackId] ?? false;
    // Muting the currently soloed channel should not leave the whole mix silent.
    if (mute == true && solo[trackId] == true) solo[trackId] = false;
    if (current == null) {
      if (mounted) setState(() {});
      return;
    }
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    final updated = current.copyWith(tracks: _applyMix(current.tracks));
    if (mounted) setState(() => arrangement = updated);
    if (wasPlaying) {
      await _restartPlayback(
        updated: updated,
        fromTick: position,
        useLoop: looping,
      );
    }
  }

  void updateTrackVolume(String trackId, double value) {
    trackVolumes[trackId] = value;
    final current = arrangement;
    if (current != null) {
      setState(() {
        arrangement = current.copyWith(tracks: _applyMix(current.tracks));
      });
    } else {
      setState(() {});
    }
  }

  Future<void> commitTrackVolumeChange() async {
    if (!playing || arrangement == null) return;
    final position = audio.positionTick;
    await _restartPlayback(
      updated: arrangement!,
      fromTick: position,
      useLoop: looping,
    );
  }

  Future<void> importSoundFont() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['sf2', 'sf3'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      if (mounted) {
        setState(() => error = 'Не вдалося прочитати файл SoundFont.');
      }
      return;
    }

    await stopPlayback();
    if (!mounted) return;
    setState(() {
      loadingSoundFont = true;
      error = null;
    });
    try {
      await audio.loadSoundFont(bytes);
      if (!mounted) return;
      setState(() {
        soundFontFilename = file.name;
        selectedPresets.clear();
      });
    } catch (exception) {
      if (mounted) {
        setState(() => error = 'Не вдалося завантажити SoundFont: $exception');
      }
    } finally {
      if (mounted) setState(() => loadingSoundFont = false);
    }
  }

  Future<void> selectSoundFontPreset(String trackId, Preset? preset) async {
    if (playing) await stopPlayback();
    audio.setTrackPreset(trackId, preset);
    if (mounted) {
      setState(() => selectedPresets[trackId] = preset);
    }
  }

  Future<void> clearSoundFont() async {
    if (playing) await stopPlayback();
    await audio.clearSoundFont();
    if (mounted) {
      setState(() {
        soundFontFilename = null;
        selectedPresets.clear();
      });
    }
  }

  void updateMasterVolume(double value) {
    setState(() => volume = value);
    unawaited(audio.setMasterVolume(value));
  }

  Future<void> updateLooping(bool value) async {
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => looping = value);
    if (wasPlaying && arrangement != null) {
      await _restartPlayback(
        updated: arrangement!,
        fromTick: position,
        useLoop: value,
      );
    }
  }

  String _formatDuration(double seconds) {
    final total = seconds.round();
    final minutes = total ~/ 60;
    final remaining = total % 60;
    return '$minutes:${remaining.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Backing Studio'),
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Інструменти робочого місця',
          icon: const Icon(Icons.tune),
          onSelected: (value) {
            switch (value) {
              case 'rhythm':
                _openWorkspaceSheet('Ритм і характер', _rhythmModule(expanded: true));
                break;
              case 'key':
                _openWorkspaceSheet('Тональність', _keyModule(expanded: true));
                break;
              case 'mixer':
                _openWorkspaceSheet('Мікшер', _mixerModule());
                break;
              case 'library':
                _openWorkspaceSheet('Мої бекінги', _savedModule(expanded: true));
                break;
              case 'events':
                _openWorkspaceSheet('Музичні події', _eventEditorModule());
                break;
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'rhythm', child: ListTile(dense: true, leading: Icon(Icons.speed), title: Text('Ритм і характер'))),
            PopupMenuItem(value: 'key', child: ListTile(dense: true, leading: Icon(Icons.key), title: Text('Тональність'))),
            PopupMenuItem(value: 'mixer', child: ListTile(dense: true, leading: Icon(Icons.tune), title: Text('Мікшер'))),
            PopupMenuItem(value: 'library', child: ListTile(dense: true, leading: Icon(Icons.library_music), title: Text('Мої бекінги'))),
            PopupMenuItem(value: 'events', child: ListTile(dense: true, leading: Icon(Icons.edit_note), title: Text('Музичні події'))),
          ],
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1040;
        if (!wide) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
            children: [
              _workspaceIntro(),
              _harmonyModule(),
              _arrangementOverview(),
              _workspaceToolStrip(),
              _fretboardModule(),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 7,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 10, 20),
                children: [
                  _workspaceIntro(),
                  _harmonyModule(),
                  _arrangementOverview(),
                  _fretboardModule(),
                ],
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              flex: 4,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(10, 16, 16, 20),
                children: [
                  _rhythmModule(),
                  _keyModule(),
                  _mixerModule(),
                  _savedModule(),
                  _eventEditorModule(),
                ],
              ),
            ),
          ],
        );
      },
    ),
    bottomNavigationBar: _transportDock(),
  );

  Widget _workspaceIntro() => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.graphic_eq, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('МУЗИЧНИЙ СЕГМЕНТ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: arrangement == null
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : arrangementDirty
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                arrangement == null ? 'Не створено' : arrangementDirty ? 'Є зміни' : 'Готовий',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            _workspaceMetric(Icons.speed, '$bpm BPM'),
            _workspaceMetric(Icons.timelapse, '$meter/$meterDenominator'),
            _workspaceMetric(Icons.piano, '${chordTokens.length} акорди'),
            _workspaceMetric(Icons.view_week_outlined, '${barsPerChord} такт${barsPerChord == 1 ? '' : 'и'} / акорд'),
          ],
        ),
      ],
    ),
  );

  Widget _workspaceMetric(IconData icon, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14),
        const SizedBox(width: 5),
        Text(label, style: Theme.of(context).textTheme.labelMedium),
      ],
    ),
  );

  Widget _workspaceToolStrip() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ActionChip(avatar: const Icon(Icons.speed, size: 17), label: const Text('Ритм'), onPressed: () => _openWorkspaceSheet('Ритм і характер', _rhythmModule(expanded: true))),
        ActionChip(avatar: const Icon(Icons.key, size: 17), label: const Text('Тональність'), onPressed: () => _openWorkspaceSheet('Тональність', _keyModule(expanded: true))),
        ActionChip(avatar: const Icon(Icons.tune, size: 17), label: const Text('Мікшер'), onPressed: () => _openWorkspaceSheet('Мікшер', _mixerModule())),
        ActionChip(avatar: const Icon(Icons.library_music, size: 17), label: const Text('Бібліотека'), onPressed: () => _openWorkspaceSheet('Мої бекінги', _savedModule(expanded: true))),
        if (arrangement != null)
          ActionChip(avatar: const Icon(Icons.edit_note, size: 17), label: const Text('Події'), onPressed: () => _openWorkspaceSheet('Музичні події', _eventEditorModule())),
      ],
    ),
  );

  Future<void> _openWorkspaceSheet(String title, Widget child) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: .88,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 8, 8),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: Theme.of(sheetContext).textTheme.titleLarge)),
                  IconButton(tooltip: 'Закрити', onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close)),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Chord? get selectedChord {
    final tokens = chordTokens;
    if (tokens.isEmpty) return null;
    final index = selectedChordIndex.clamp(0, tokens.length - 1).toInt();
    return Chord.parse(tokens[index]);
  }

  Widget _workspaceFretboard({required bool expanded}) {
    final chord = selectedChord;
    final fingering = showChordShape && chord != null
        ? chord.shapes.first
        : null;
    return FretboardView(
      frets: 17,
      cellWidth: (expanded ? 58 : 42) * fretboardZoom,
      cellHeight: (expanded ? 58 : 44) * fretboardZoom,
      fingering: fingering,
      showAllNotes: !showScaleOnly && !showChordShape,
      showMutedNotes: showScaleOnly || showChordShape,
      mutedMarkers: showChordShape,
      highlightPitchClasses: showChordShape
          ? null
          : showScaleOnly
          ? {
              ...ScaleDefinition.pitchClasses(
                root,
                scale,
                descending: scale == MusicalScale.melodicMinor,
              ),
            }
          : null,
      rootPitchClass: showChordShape ? chord?.root : root,
      controller: expanded ? null : workspaceFretboardScroll,
      onNoteTap: (midi) => unawaited(audio.auditionNote(midi)),
    );
  }

  Future<void> openFretboardFullscreen() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Гриф'),
            actions: [
              IconButton(
                tooltip: 'Підсвічування гами',
                onPressed: () => setState(() {
                  showScaleOnly = !showScaleOnly;
                  if (showScaleOnly) showChordShape = false;
                }),
                icon: Icon(
                  showScaleOnly ? Icons.filter_alt : Icons.filter_alt_off,
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<int>(
                      value: root,
                      items: List.generate(
                        12,
                        (index) => DropdownMenuItem(
                          value: index,
                          child: Text(roots[index]),
                        ),
                      ),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            root = value;
                            automaticKey = false;
                          });
                        }
                      },
                    ),
                    DropdownButton<MusicalScale>(
                      value: scale,
                      items: MusicalScale.values
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(ScaleDefinition.labels[value]!),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) setState(() => scale = value);
                      },
                    ),
                    FilterChip(
                      label: const Text('Лише ноти гами'),
                      selected: showScaleOnly && !showChordShape,
                      onSelected: (value) => setState(() {
                        showScaleOnly = value;
                        if (value) showChordShape = false;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _workspaceFretboard(expanded: true),
                const SizedBox(height: 8),
                Text(
                  'Натискай на ноти, щоб почути їх. Прокручуй гриф горизонтально.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _harmonyModule() => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              const Icon(Icons.music_note),
              Text('Гармонія', style: Theme.of(context).textTheme.titleLarge),
              Chip(
                avatar: Icon(
                  chordsConfirmed ? Icons.check_circle : Icons.edit,
                  size: 16,
                ),
                label: Text(chordsConfirmed ? 'Підтверджено' : 'Чернетка'),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Збери послідовність. Кожен акорд можна вибрати, змінити або переставити.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: progression,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Акорди',
              hintText: 'Am F C G',
              border: OutlineInputBorder(),
              helperText: 'Розділяй акорди пробілами',
            ),
            onChanged: (_) => _markChordsDirty(),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (var index = 0; index < chordTokens.length; index++)
                InputChip(
                  label: Text(chordTokens[index]),
                  selected: selectedChordIndex == index,
                  onPressed: () => setState(() => selectedChordIndex = index),
                  onDeleted: () {
                    final tokens = chordTokens.toList()..removeAt(index);
                    progression.text = tokens.join(' ');
                    _markChordsDirty();
                    setState(() {
                      selectedChordIndex = tokens.isEmpty
                          ? 0
                          : selectedChordIndex
                                .clamp(0, tokens.length - 1)
                                .toInt();
                    });
                  },
                ),
              ActionChip(
                avatar: const Icon(Icons.add),
                label: const Text('Додати акорд'),
                onPressed: () => chooseChord(),
              ),
            ],
          ),
          if (chordTokens.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Обрано: ${chordTokens[selectedChordIndex.clamp(0, chordTokens.length - 1).toInt()]}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Пересунути ліворуч',
                  visualDensity: VisualDensity.compact,
                  onPressed: selectedChordIndex == 0
                      ? null
                      : () => _moveChord(selectedChordIndex, -1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Пересунути праворуч',
                  visualDensity: VisualDensity.compact,
                  onPressed: selectedChordIndex >= chordTokens.length - 1
                      ? null
                      : () => _moveChord(selectedChordIndex, 1),
                  icon: const Icon(Icons.chevron_right),
                ),
                TextButton.icon(
                  onPressed: () => chooseChord(
                    replaceIndex: selectedChordIndex
                        .clamp(0, chordTokens.length - 1)
                        .toInt(),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Змінити'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: confirmChords,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Підтвердити акорди'),
              ),
              if (keyCandidates.isNotEmpty && chordsConfirmed)
                SizedBox(
                  width: 220,
                  child: Text(
                    'Ймовірна тональність: ${roots[keyCandidates.first.root]} ${keyCandidates.first.mode == MusicalMode.minor ? 'мінор' : 'мажор'}',
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _fretboardModule() => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: false,
      leading: const Icon(Icons.piano),
      title: const Text('Гітарний гриф'),
      subtitle: const Text('Прослуховування нот і візуалізація аплікатур'),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            IconButton(
              tooltip: 'Зменшити гриф',
              onPressed: fretboardZoom <= .7 ? null : () => setState(() => fretboardZoom = (fretboardZoom - .1).clamp(.7, 1.6).toDouble()),
              icon: const Icon(Icons.remove),
            ),
            Text('${(fretboardZoom * 100).round()}%'),
            IconButton(
              tooltip: 'Збільшити гриф',
              onPressed: fretboardZoom >= 1.6 ? null : () => setState(() => fretboardZoom = (fretboardZoom + .1).clamp(.7, 1.6).toDouble()),
              icon: const Icon(Icons.add),
            ),
            IconButton(tooltip: 'Розгорнути гриф', onPressed: openFretboardFullscreen, icon: const Icon(Icons.open_in_full)),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (chordTokens.isNotEmpty)
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<int>(
                  initialValue: selectedChordIndex.clamp(0, chordTokens.length - 1).toInt(),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Акорд на грифі'),
                  items: [
                    for (var index = 0; index < chordTokens.length; index++)
                      DropdownMenuItem(value: index, child: Text(chordTokens[index])),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => selectedChordIndex = value);
                  },
                ),
              ),
            FilterChip(
              label: const Text('Гама'),
              selected: showScaleOnly && !showChordShape,
              onSelected: (value) => setState(() {
                showScaleOnly = value;
                if (value) showChordShape = false;
              }),
            ),
            FilterChip(
              label: const Text('Аплікатура'),
              selected: showChordShape,
              onSelected: (value) => setState(() {
                showChordShape = value;
                if (value) showScaleOnly = false;
              }),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Listener(
          onPointerSignal: (signal) {
            if (signal is PointerScrollEvent && workspaceFretboardScroll.hasClients) {
              final delta = signal.scrollDelta.dy != 0 ? signal.scrollDelta.dy : signal.scrollDelta.dx;
              final position = workspaceFretboardScroll.position;
              workspaceFretboardScroll.jumpTo((position.pixels + delta).clamp(0.0, position.maxScrollExtent).toDouble());
            }
          },
          child: _workspaceFretboard(expanded: false),
        ),
        const SizedBox(height: 6),
        Text('Торкнися ноти, щоб почути її. Гриф можна прокручувати горизонтально.', style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );

  Widget _rhythmModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.speed),
      title: const Text('Ритм і характер'),
      subtitle: Text(
        '$bpm BPM · $meter/$meterDenominator · $barsPerChord такти на акорд',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      children: [
        Row(
          children: [
            const Expanded(child: Text('Темп')),
            Text('$bpm BPM', style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
        Slider(
          value: bpm.toDouble(),
          min: 40,
          max: 220,
          divisions: 180,
          onChanged: (value) {
            setState(() => bpm = value.round());
            invalidateArrangement();
          },
        ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Розмір'),
            DropdownButton<String>(
              value: '$meter/$meterDenominator',
              items: const [
                DropdownMenuItem(value: '3/4', child: Text('3/4')),
                DropdownMenuItem(value: '4/4', child: Text('4/4')),
                DropdownMenuItem(value: '5/4', child: Text('5/4')),
                DropdownMenuItem(value: '6/4', child: Text('6/4')),
                DropdownMenuItem(value: '7/4', child: Text('7/4')),
                DropdownMenuItem(value: '6/8', child: Text('6/8')),
              ],
              onChanged: (value) {
                if (value == null) return;
                final parts = value.split('/');
                setState(() {
                  meter = int.parse(parts[0]);
                  meterDenominator = int.parse(parts[1]);
                });
                invalidateArrangement();
              },
            ),
            const Text('Такти на акорд'),
            DropdownButton<int>(
              value: barsPerChord,
              items: const [
                DropdownMenuItem(value: 1, child: Text('1')),
                DropdownMenuItem(value: 2, child: Text('2')),
                DropdownMenuItem(value: 4, child: Text('4')),
              ],
              onChanged: (value) {
                setState(() => barsPerChord = value ?? 2);
                invalidateArrangement();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text('Стиль бекінгу'),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in BackingStyle.values)
              ChoiceChip(
                label: Text(switch (option) {
                  BackingStyle.acoustic => 'Акустика',
                  BackingStyle.rock => 'Рок',
                  BackingStyle.ballad => 'Балада',
                  BackingStyle.blues => 'Блюз',
                }),
                selected: style == option,
                onSelected: (_) {
                  setState(() => style = option);
                  invalidateArrangement();
                },
              ),
          ],
        ),
      ],
    ),
  );

  Widget _keyModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.key),
      title: const Text('Тональність'),
      subtitle: Text('${roots[root]} · ${minorMode ? 'мінор' : 'мажор'}'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Підбирати після підтвердження акордів'),
          subtitle: const Text('Аналіз не запускається під час набору.'),
          value: automaticKey,
          onChanged: (value) {
            setState(() => automaticKey = value);
            if (value && chordsConfirmed) confirmChords();
            invalidateArrangement();
          },
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: root,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Тоніка'),
                items: List.generate(
                  12,
                  (index) =>
                      DropdownMenuItem(value: index, child: Text(roots[index])),
                ),
                onChanged: automaticKey
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() {
                          root = value;
                          scale = minorMode
                              ? MusicalScale.naturalMinor
                              : MusicalScale.major;
                        });
                        invalidateArrangement();
                      },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Мажор')),
                  ButtonSegment(value: true, label: Text('Мінор')),
                ],
                selected: {minorMode},
                onSelectionChanged: automaticKey
                    ? null
                    : (selection) {
                        setState(() {
                          minorMode = selection.first;
                          scale = minorMode
                              ? MusicalScale.naturalMinor
                              : MusicalScale.major;
                        });
                        invalidateArrangement();
                      },
              ),
            ),
          ],
        ),
        if (keyCandidates.length > 1 && chordsConfirmed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Інші варіанти: ${keyCandidates.skip(1).map((key) => '${roots[key.root]} ${key.mode == MusicalMode.minor ? 'мінор' : 'мажор'}').join(' · ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _mixerModule() => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tune),
              const SizedBox(width: 8),
              Text('Мікшер', style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Кожна доріжка регулюється окремо. MASTER — фінальний рівень усього міксу після всіх доріжок.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _masterFader(),
                const SizedBox(width: 8),
                const SizedBox(height: 148, child: VerticalDivider(width: 1)),
                const SizedBox(width: 8),
                for (final track in arrangement?.tracks ?? defaultTracks)
                  _mixerChannel(track),
              ],
            ),
          ),
          const Divider(height: 24),
          _soundFontModule(),
        ],
      ),
    ),
  );

  Widget _masterFader() => SizedBox(
    width: 66,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'MASTER',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 38,
          height: 118,
          child: RotatedBox(
            quarterTurns: 3,
            child: SizedBox(
              width: 118,
              child: Slider(
                value: volume,
                min: 0,
                max: 1,
                divisions: 40,
                onChanged: updateMasterVolume,
              ),
            ),
          ),
        ),
        Text(
          '${(volume * 100).round()}%',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: 4),
        const Icon(Icons.output, size: 18),
      ],
    ),
  );

  Widget _mixerChannel(ArrangementTrack track) {
    final isMuted = muted[track.id] ?? track.muted;
    final isSolo = solo[track.id] ?? track.solo;
    final level = trackVolumes[track.id] ?? track.volume;
    return SizedBox(
      width: 84,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            track.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: 38,
            height: 118,
            child: RotatedBox(
              quarterTurns: 3,
              child: SizedBox(
                width: 118,
                child: Slider(
                  value: level,
                  min: 0,
                  max: 1,
                  divisions: 40,
                  onChanged: (value) => updateTrackVolume(track.id, value),
                  onChangeEnd: (_) => commitTrackVolumeChange(),
                ),
              ),
            ),
          ),
          Text(
            '${(level * 100).round()}%',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: isMuted ? 'Увімкнути доріжку' : 'Вимкнути доріжку',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                onPressed: () => updateTrackMix(track.id, mute: !isMuted),
                icon: Icon(
                  isMuted ? Icons.volume_off : Icons.volume_up,
                  size: 16,
                ),
              ),
              IconButton(
                tooltip: isSolo ? 'Вимкнути Solo' : 'Слухати лише цю доріжку',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                onPressed: () => updateTrackMix(track.id, isSolo: !isSolo),
                icon: Icon(
                  isSolo ? Icons.headphones : Icons.headphones_outlined,
                  size: 16,
                  color: isSolo ? Theme.of(context).colorScheme.primary : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _soundFontModule() => ExpansionTile(
    leading: const Icon(Icons.piano),
    title: const Text('Тембри та інструменти'),
    subtitle: Text(soundFontFilename ?? 'Процедурні тембри'),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              soundFontFilename ?? 'SoundFont SF2 / SF3 не завантажено',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: loadingSoundFont ? null : importSoundFont,
            icon: loadingSoundFont
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.folder_open),
            label: Text(loadingSoundFont ? 'Завантаження…' : 'Відкрити'),
          ),
          if (audio.soundFontBank != null)
            IconButton(
              onPressed: clearSoundFont,
              tooltip: 'Вивантажити SoundFont',
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      if (audio.soundFontBank != null) ...[
        const SizedBox(height: 10),
        Text(
          '${audio.soundFontBank!.name} · ${audio.soundFontBank!.presets.length} пресетів',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        for (final track in const [
          (id: 'bass', label: 'Бас'),
          (id: 'harmony', label: 'Гармонія'),
          (id: 'melody', label: 'Мелодія'),
        ])
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DropdownButtonFormField<Preset?>(
              initialValue: selectedPresets[track.id],
              isExpanded: true,
              decoration: InputDecoration(labelText: track.label),
              items: [
                const DropdownMenuItem<Preset?>(
                  value: null,
                  child: Text('Процедурний тембр'),
                ),
                ...audio.soundFontBank!.presets.map(
                  (preset) => DropdownMenuItem<Preset?>(
                    value: preset,
                    child: Text(
                      '${preset.name} · ${preset.program}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (preset) => selectSoundFontPreset(track.id, preset),
            ),
          ),
      ],
    ],
  );

  Widget _arrangementOverview() {
    final current = arrangement;
    final previewStepsPerBeat = 16 ~/ (current?.meterDenominator ?? meterDenominator);
    if (current == null) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.view_timeline_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ТАЙМЛАЙН СЕГМЕНТА',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing: .8, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text('Очікує генерації', style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
              const SizedBox(height: 6),
              Text('Тут ти зможеш бачити й змінювати розміщення кожної партії.', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 14),
              if (chordTokens.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      SizedBox(width: 62, child: Text('АКОРДИ', style: Theme.of(context).textTheme.labelSmall)),
                      Expanded(
                        child: Row(
                          children: [
                            for (final chord in chordTokens)
                              Expanded(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(5)),
                                  child: Center(child: Text(chord, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700))),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Container(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: 62),
                        for (var beat = 1; beat <= meter; beat++)
                          Expanded(child: Center(child: Text('$beat', style: Theme.of(context).textTheme.labelSmall))),
                      ],
                    ),
                    const SizedBox(height: 5),
                    for (final track in defaultTracks)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(
                          children: [
                            SizedBox(width: 62, child: Text(track.name, style: Theme.of(context).textTheme.labelSmall)),
                            Expanded(
                              child: Row(
                                children: [
                                  for (var beat = 0; beat < meter; beat++)
                                    Expanded(
                                      child: Row(
                                        children: [
                                          for (var step = 0; step < previewStepsPerBeat; step++)
                                            Expanded(
                                              child: Container(
                                                height: 25,
                                                margin: const EdgeInsets.symmetric(horizontal: .5),
                                                decoration: BoxDecoration(
                                                  color: _trackColor(track.kind).withValues(alpha: step == 0 ? .16 : .07),
                                                  border: Border(left: BorderSide(color: _trackColor(track.kind).withValues(alpha: step == 0 ? .38 : .14))),
                                                  borderRadius: BorderRadius.circular(2),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.touch_app_outlined, size: 17, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      chordsConfirmed ? 'Сегмент готовий до створення.' : 'Підтверди гармонію, щоб підготувати сегмент.',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final stepsPerBar = current.meterNumerator * 16 ~/ current.meterDenominator;
    final stepsPerBeat = 16 ~/ current.meterDenominator;
    final barCount = ((current.loopEndTick - current.loopStartTick) / current.ticksPerBar).ceil();
    final timelineWidth = barCount * 96.0;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.view_timeline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ТАЙМЛАЙН СЕГМЕНТА',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing: .8, fontWeight: FontWeight.w800),
                  ),
                ),
                Text('${current.notes.length} подій', style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              arrangementDirty
                  ? 'Параметри змінилися. Створи оновлений сегмент, щоб застосувати їх.'
                  : 'Горизонтальна сітка: такти → долі → шістнадцяті. Прокручуй, щоб оглянути весь сегмент.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 76,
                  child: Column(
                    children: [
                      const SizedBox(height: 22),
                      for (final track in current.tracks)
                        SizedBox(
                          height: 34,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(track.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: timelineWidth,
                      child: Column(
                        children: [
                          SizedBox(
                            height: 22,
                            child: Row(
                              children: [
                                for (var bar = 0; bar < barCount; bar++)
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text('Такт ${bar + 1}', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          for (final track in current.tracks)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: SizedBox(
                                height: 32,
                                child: ValueListenableBuilder<int>(
                                  valueListenable: _playheadPosition,
                                  builder: (context, tick, _) => CustomPaint(
                                    size: Size(timelineWidth, 32),
                                    painter: _TrackLanePainter(
                                      notes: current.notes.where((note) => note.trackId == track.id).toList(growable: false),
                                      loopStart: current.loopStartTick,
                                      loopEnd: current.loopEndTick,
                                      ticksPerBar: current.ticksPerBar,
                                      stepsPerBar: stepsPerBar,
                                      stepsPerBeat: stepsPerBeat,
                                      playheadTick: tick,
                                      color: _trackColor(track.kind),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.swipe, size: 16, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Поточний перегляд показує події. Редагування розміщення буде наступним UI-кроком.', style: Theme.of(context).textTheme.labelSmall),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Color _trackColor(ArrangementTrackKind kind) => switch (kind) {
    ArrangementTrackKind.percussion => const Color(0xffd49b68),
    ArrangementTrackKind.bass => const Color(0xff7ea9d8),
    ArrangementTrackKind.chords => const Color(0xff8fbf9c),
    ArrangementTrackKind.melody => const Color(0xffbd9bd8),
    ArrangementTrackKind.other => Colors.grey,
  };

  Widget _eventEditorModule() {
    final current = arrangement;
    if (current == null) return const SizedBox.shrink();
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
              onPressed: () => _editArrangementNote(),
              icon: const Icon(Icons.add),
              label: const Text('Додати подію'),
            ),
          ),
          for (final note in current.notes.take(40))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${current.tracks.firstWhere((track) => track.id == note.trackId).name} · ${_midiName(note.midi)}',
              ),
              subtitle: Text(
                'Тактова позиція: ${note.startTick} ticks · довжина ${note.durationTicks}',
              ),
              onTap: () => _editArrangementNote(note),
              trailing: IconButton(
                tooltip: 'Видалити подію',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deleteArrangementNote(note),
              ),
            ),
          if (current.notes.length > 40) const Text('Показано перші 40 подій.'),
        ],
      ),
    );
  }

  Widget _savedModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.library_music),
      title: const Text('Мої бекінги'),
      subtitle: Text(
        loadingSavedArrangements
            ? 'Завантаження…'
            : '${savedArrangements.length} збережених послідовностей',
      ),
      children: [
        if (savedArrangements.isEmpty && !loadingSavedArrangements)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Збережені бекінги з’являться тут.'),
          ),
        for (final saved in savedArrangements)
          ListTile(
            leading: Icon(
              arrangement?.id == saved.id
                  ? Icons.radio_button_checked
                  : Icons.music_note,
              color: arrangement?.id == saved.id
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            title: Text(saved.name),
            subtitle: Text(
              '${saved.sourceChords.join(' · ')} · ${saved.bpm} BPM · ${saved.notes.length} подій',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _restoreArrangement(saved),
            trailing: IconButton(
              tooltip: 'Видалити бекінг',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _deleteSavedArrangement(saved),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Wrap(
            spacing: 8,
            children: [
              if (arrangement != null)
                TextButton.icon(
                  onPressed: _copyArrangementSequence,
                  icon: const Icon(Icons.copy),
                  label: const Text('Копіювати JSON'),
                ),
              TextButton.icon(
                onPressed: _importArrangementSequence,
                icon: const Icon(Icons.input),
                label: const Text('Імпортувати послідовність'),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _transportProgress(
    MusicArrangement? current,
    bool canPlay,
  ) => ValueListenableBuilder<int>(
    valueListenable: _playheadPosition,
    builder: (context, tick, _) {
      if (current == null) {
        return const Text('Підтверди акорди, щоб створити бекінг.');
      }
      final progress =
          ((tick - current.loopStartTick) /
                  (current.loopEndTick - current.loopStartTick))
              .clamp(0.0, 1.0)
              .toDouble();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            arrangementDirty
                ? 'Параметри змінені · потрібне оновлення'
                : '${current.name} · ${_formatDuration(current.durationSeconds)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: canPlay ? progress : 0),
          const SizedBox(height: 2),
          Text(
            '${_formatDuration((tick - current.loopStartTick) * 60 / (current.ticksPerQuarter * current.bpm))} · ${current.bpm} BPM · ${current.meterNumerator}/${current.meterDenominator}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      );
    },
  );

  Widget _transportDock() {
    final current = arrangement;
    final canPlay = current != null && !arrangementDirty;
    final playButton = IconButton.filled(
      tooltip: playing ? 'Пауза' : 'Відтворити',
      onPressed: canPlay ? togglePlayback : null,
      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
    );
    final stopButton = IconButton(
      tooltip: 'Зупинити',
      onPressed: canPlay ? stopPlayback : null,
      icon: const Icon(Icons.stop),
    );
    final loopControl = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Loop', style: TextStyle(fontSize: 12)),
        Switch(value: looping, onChanged: updateLooping),
      ],
    );
    final saveButton = current != null && !arrangementDirty
        ? IconButton(
            tooltip: 'Зберегти бекінг',
            onPressed: _saveCurrentArrangement,
            icon: const Icon(Icons.save_outlined),
          )
        : const SizedBox.shrink();
    final generateButton = FilledButton.icon(
      onPressed: generating || !chordsConfirmed ? null : generate,
      icon: generating
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.auto_awesome),
      label: Text(generating ? 'Створення…' : 'Створити бекінг'),
    );
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 720) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        playButton,
                        stopButton,
                        const SizedBox(width: 8),
                        Expanded(child: _transportProgress(current, canPlay)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        loopControl,
                        const Spacer(),
                        saveButton,
                        const SizedBox(width: 4),
                        Flexible(child: generateButton),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  playButton,
                  stopButton,
                  const SizedBox(width: 8),
                  Expanded(child: _transportProgress(current, canPlay)),
                  const SizedBox(width: 10),
                  loopControl,
                  const SizedBox(width: 8),
                  saveButton,
                  generateButton,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TrackLanePainter extends CustomPainter {
  final List<ArrangementNote> notes;
  final int loopStart, loopEnd, ticksPerBar, stepsPerBar, stepsPerBeat, playheadTick;
  final Color color;
  const _TrackLanePainter({
    required this.notes,
    required this.loopStart,
    required this.loopEnd,
    required this.ticksPerBar,
    required this.stepsPerBar,
    required this.stepsPerBeat,
    required this.playheadTick,
    required this.color,
  });
  @override
  void paint(Canvas canvas, Size size) {
    final total = (loopEnd - loopStart).clamp(1, 1 << 30).toDouble();
    final background = Paint()..color = color.withValues(alpha: .09);
    final grid = Paint()
      ..color = color.withValues(alpha: .24)
      ..strokeWidth = 1;
    final events = Paint()..color = color;
    final cursor = Paint()
      ..color = const Color(0xffe4a95d)
      ..strokeWidth = 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5)),
      background,
    );
    final stepCount = ((loopEnd - loopStart) / ticksPerBar * stepsPerBar).ceil();
    for (var step = 0; step <= stepCount; step++) {
      final tick = loopStart + (step * ticksPerBar / stepsPerBar).round();
      if (tick > loopEnd) continue;
      final x = (tick - loopStart) / total * size.width;
      final isBar = step % stepsPerBar == 0;
      final isBeat = step % stepsPerBeat == 0;
      grid.strokeWidth = isBar ? 1.4 : isBeat ? 1.0 : .5;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (final note in notes) {
      final left = (note.startTick - loopStart) / total * size.width;
      final right =
          (note.startTick + note.durationTicks - loopStart) /
          total *
          size.width;
      final rect = Rect.fromLTWH(
        left.clamp(0.0, size.width).toDouble(),
        size.height * .2,
        (right - left).clamp(2.0, size.width).toDouble(),
        size.height * .6,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        events,
      );
    }
    final x = (playheadTick - loopStart) / total * size.width;
    if (x >= 0 && x <= size.width)
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), cursor);
  }

  @override
  bool shouldRepaint(covariant _TrackLanePainter old) =>
      old.notes != notes ||
      old.loopStart != loopStart ||
      old.loopEnd != loopEnd ||
      old.ticksPerBar != ticksPerBar ||
      old.stepsPerBar != stepsPerBar ||
      old.stepsPerBeat != stepsPerBeat ||
      old.playheadTick != playheadTick ||
      old.color != color;
}
