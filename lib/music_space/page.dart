import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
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
  final fretboardScroll = ScrollController();
  final workspaceFretboardScroll = ScrollController();
  late final ArrangementAudioBackend audio;
  final ArrangementStore arrangementStore = ArrangementStore();
  List<MusicArrangement> savedArrangements = [];
  bool loadingSavedArrangements = false;
  Timer? _positionTimer;

  int tab = 0;
  int bpm = 92;
  int meter = 4;
  int meterDenominator = 4;
  int barsPerChord = 2;
  int root = 9;
  int resumeTick = 0;
  int playheadTick = 0;
  bool playing = false;
  bool looping = true;
  bool minorMode = true;
  bool automaticKey = true;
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
      if (!mounted || !playing || arrangement == null) return;
      final position = audio.positionTick;
      if (!audio.isPlaying) {
        setState(() {
          playing = false;
          resumeTick = arrangement!.loopStartTick;
          playheadTick = arrangement!.loopEndTick;
        });
      } else if (position != playheadTick) {
        setState(() => playheadTick = position);
      }
    });
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    unawaited(audio.dispose());
    progression.dispose();
    fretboardScroll.dispose();
    workspaceFretboardScroll.dispose();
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
      bpm = saved.bpm;
      meter = saved.meterNumerator;
      meterDenominator = saved.meterDenominator;
      barsPerChord = saved.barsPerChord.clamp(1, 8).toInt();
      if (saved.keyRoot != null) root = saved.keyRoot!;
      if (saved.keyMode != null) {
        minorMode = saved.keyMode == MusicalMode.minor;
      }
      if (matchingStyles.isNotEmpty) style = matchingStyles.first;
      for (final track in saved.tracks) {
        muted[track.id] = track.muted;
        solo[track.id] = track.solo;
        trackVolumes[track.id] = track.volume;
      }
      resumeTick = saved.loopStartTick;
      playheadTick = saved.loopStartTick;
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
    unawaited(audio.stop());
    if (!mounted) return;
    setState(() {
      arrangement = null;
      error = null;
      playing = false;
      resumeTick = 0;
      playheadTick = 0;
    });
  }

  Future<void> stopPlayback() async {
    await audio.stop();
    if (!mounted) return;
    setState(() {
      playing = false;
      resumeTick = arrangement?.loopStartTick ?? 0;
      playheadTick = resumeTick;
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

  void _appendChordToken(String chord) {
    final current = progression.text.trim();
    progression.text = current.isEmpty ? chord : '$current $chord';
    _updateDetectedKey();
    invalidateArrangement();
  }

  Future<void> chooseChord() async {
    await stopPlayback();
    if (!mounted) return;
    var selectedRoot = root;
    var selectedQuality = style == BackingStyle.blues
        ? '7'
        : minorMode
        ? 'm'
        : '';
    final chord = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('Додати акорд'),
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
              child: const Text('Додати'),
            ),
          ],
        ),
      ),
    );
    if (chord == null || !mounted) return;
    final current = progression.text.trim();
    progression.text = current.isEmpty ? chord : '$current $chord';
    _updateDetectedKey();
    invalidateArrangement();
  }

  Future<void> generate() async {
    await stopPlayback();
    if (!mounted) return;
    setState(() {
      generating = true;
      error = null;
    });
    try {
      final chords = BackingTrackEngine.parseProgression(progression.text);
      final detected = MusicalKeyDetector.detectChords(chords);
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
        keyCandidates = detected;
        if (automaticKey && detectedKey != null) {
          root = activeRoot;
          minorMode = activeMode == MusicalMode.minor;
          scale = minorMode ? MusicalScale.naturalMinor : MusicalScale.major;
        }
        generating = false;
        resumeTick = mixed.loopStartTick;
        playheadTick = mixed.loopStartTick;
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
          error = 'Не вдалося створити акомпанемент: $exception';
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
    if (current == null) return;
    if (playing) {
      final position = await audio.pause();
      if (!mounted) return;
      setState(() {
        playing = false;
        resumeTick = position;
        playheadTick = position;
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
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['sf2', 'sf3'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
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

  Widget _sectionCard({
    required String title,
    String? subtitle,
    required Widget child,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Музична майстерня')),
    body: Column(
      children: [
        NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (value) async {
            if (playing) await stopPlayback();
            if (mounted) setState(() => tab = value);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.auto_awesome),
              label: 'Генератор',
            ),
            NavigationDestination(icon: Icon(Icons.music_note), label: 'Гриф'),
            NavigationDestination(
              icon: Icon(Icons.school_outlined),
              label: 'Навчання',
            ),
            NavigationDestination(icon: Icon(Icons.graphic_eq), label: 'Звук'),
          ],
        ),
        Expanded(
          child: IndexedStack(
            index: tab,
            children: [
              generatorView(),
              fretboardView(),
              learningView(),
              audioView(),
            ],
          ),
        ),
      ],
    ),
  );

  Chord? get selectedChord {
    final tokens = chordTokens;
    if (tokens.isEmpty) return null;
    final index = selectedChordIndex.clamp(0, tokens.length - 1);
    return Chord.parse(tokens[index]);
  }

  Widget _workspaceFretboard({required bool expanded}) {
    final chord = selectedChord;
    final fingering = showChordShape && chord != null
        ? chord.shapes.first
        : null;
    return FretboardView(
      frets: 17,
      cellWidth: expanded ? 58 : 42,
      cellHeight: expanded ? 58 : 44,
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

  Widget generatorView() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
    children: [
      Text(
        'Генератор backing track',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 4),
      const Text(
        'Створи власний акомпанемент із гармонії, басу, ударних і мелодичної партії. Усі партії генеруються окремо та звучать на спільному аудіогодиннику.',
      ),
      const SizedBox(height: 16),
      _sectionCard(
        title: 'Гармонія',
        subtitle: 'Введи акорди або склади послідовність через конструктор.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: progression,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Послідовність акордів',
                hintText: 'Am F C G',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) {
                _updateDetectedKey();
                invalidateArrangement();
              },
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (var index = 0; index < chordTokens.length; index++)
                  InputChip(
                    label: Text(chordTokens[index]),
                    onDeleted: () {
                      final tokens = chordTokens.toList();
                      tokens.removeAt(index);
                      progression.text = tokens.join(' ');
                      _updateDetectedKey();
                      invalidateArrangement();
                    },
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add),
                  label: const Text('Додати акорд'),
                  onPressed: chooseChord,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Швидкий вибір акордів у поточній тональності',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final chord in diatonicChords)
                  ActionChip(
                    label: Text(chord),
                    onPressed: () => _appendChordToken(chord),
                  ),
              ],
            ),
          ],
        ),
      ),
      _sectionCard(
        title: 'Гриф · контекст акордів',
        subtitle: 'Гриф доступний прямо під час складання бекінгу.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${roots[root]} · ${ScaleDefinition.labels[scale]}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Відкрити гриф на весь екран',
                  onPressed: openFretboardFullscreen,
                  icon: const Icon(Icons.fullscreen),
                ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 6,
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
                      invalidateArrangement();
                    }
                  },
                ),
                DropdownButton<MusicalScale>(
                  isExpanded: true,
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
                if (chordTokens.isNotEmpty)
                  DropdownButton<int>(
                    value: selectedChordIndex
                        .clamp(0, chordTokens.length - 1)
                        .toInt(),
                    items: [
                      for (var index = 0; index < chordTokens.length; index++)
                        DropdownMenuItem(
                          value: index,
                          child: Text(chordTokens[index]),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => selectedChordIndex = value);
                      }
                    },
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
                  label: const Text('Форма акорду'),
                  selected: showChordShape,
                  onSelected: (value) => setState(() {
                    showChordShape = value;
                    if (value) showScaleOnly = false;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _workspaceFretboard(expanded: false),
          ],
        ),
      ),
      _sectionCard(
        title: 'Ритм і темп',
        subtitle:
            'Керуй швидкістю, музичним розміром і довжиною гармонічного циклу.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Темп')),
                Text('$bpm BPM', style: Theme.of(context).textTheme.titleSmall),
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
            const SizedBox(height: 4),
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
            const SizedBox(height: 12),
            const Text('Стиль акомпанементу'),
            const SizedBox(height: 8),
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
      ),
      _sectionCard(
        title: 'Тональність',
        subtitle:
            'Тональний центр автоматично оцінюється за введеними акордами.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Автовизначення з акордів'),
              value: automaticKey,
              onChanged: (value) {
                setState(() => automaticKey = value);
                if (value) _updateDetectedKey();
                invalidateArrangement();
              },
            ),
            if (automaticKey && keyCandidates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Найімовірніше: ${roots[keyCandidates.first.root]} ${keyCandidates.first.mode == MusicalMode.minor ? 'мінор' : 'мажор'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            Wrap(
              spacing: 14,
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
                  onChanged: automaticKey
                      ? null
                      : (value) {
                          setState(() => root = value ?? 9);
                          invalidateArrangement();
                        },
                ),
                SegmentedButton<bool>(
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
              ],
            ),
          ],
        ),
      ),
      Card(
        margin: const EdgeInsets.only(bottom: 14),
        child: ExpansionTile(
          initiallyExpanded: false,
          title: const Text('Мікшер'),
          subtitle: const Text('Mute, Solo та рівні окремих партій'),
          leading: const Icon(Icons.tune),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          children: [
            for (final track in arrangement?.tracks ?? defaultTracks)
              _trackRow(track),
          ],
        ),
      ),
      _sectionCard(
        title: 'Майстер-гучність',
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(child: Text('Загальний рівень')),
                Text('${(volume * 100).round()}%'),
              ],
            ),
            Slider(
              value: volume,
              min: 0,
              max: 1,
              divisions: 20,
              onChanged: updateMasterVolume,
            ),
          ],
        ),
      ),
      FilledButton.icon(
        onPressed: generating ? null : generate,
        icon: generating
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.auto_awesome),
        label: Text(
          generating ? 'Створюю партії…' : 'Згенерувати акомпанемент',
        ),
      ),
      if (error != null) ...[
        const SizedBox(height: 10),
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
      if (arrangement != null) ...[
        const SizedBox(height: 14),
        _sectionCard(
          title: 'Готовий backing track',
          subtitle:
              '${arrangement!.notes.length} музичних подій · ${arrangement!.tracks.length} доріжки',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.schedule, size: 18),
                  const SizedBox(width: 8),
                  Text(_formatDuration(arrangement!.durationSeconds)),
                  const SizedBox(width: 14),
                  const Icon(Icons.speed, size: 18),
                  const SizedBox(width: 6),
                  Text('$bpm BPM · $meter/$meterDenominator'),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: togglePlayback,
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    label: Text(playing ? 'Пауза' : 'Слухати'),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Зупинити',
                    onPressed: stopPlayback,
                    icon: const Icon(Icons.stop),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Loop'),
                      Switch(value: looping, onChanged: updateLooping),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _saveCurrentArrangement,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Зберегти послідовність'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _copyArrangementSequence,
                    icon: const Icon(Icons.data_object),
                    label: const Text('Копіювати JSON'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: arrangement!.loopEndTick == arrangement!.loopStartTick
                    ? 0
                    : ((playheadTick - arrangement!.loopStartTick) /
                              (arrangement!.loopEndTick -
                                  arrangement!.loopStartTick))
                          .clamp(0.0, 1.0)
                          .toDouble(),
              ),
              const SizedBox(height: 6),
              Text(
                'Позиція: ${_formatDuration((playheadTick - arrangement!.loopStartTick) * 60 / (arrangement!.ticksPerQuarter * arrangement!.bpm))}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
      if (arrangement != null)
        Card(
          margin: const EdgeInsets.only(top: 12),
          child: ExpansionTile(
            title: const Text('Редактор музичних подій'),
            subtitle: Text(
              '${arrangement!.notes.length} нотних та ударних подій · редагування окремо',
            ),
            leading: const Icon(Icons.edit_note),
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
              for (final note in arrangement!.notes.take(100))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${arrangement!.tracks.firstWhere((track) => track.id == note.trackId).name} · ${_midiName(note.midi)}',
                  ),
                  subtitle: Text(
                    'Тактова позиція: ${note.startTick} ticks · довжина ${note.durationTicks} · velocity ${note.velocity.toStringAsFixed(2)}',
                  ),
                  onTap: () => _editArrangementNote(note),
                  trailing: IconButton(
                    tooltip: 'Видалити подію',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _deleteArrangementNote(note),
                  ),
                ),
              if (arrangement!.notes.length > 100)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Показано 100 із ${arrangement!.notes.length}. Усі події зберігаються в послідовності.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      Card(
        margin: const EdgeInsets.only(top: 12, bottom: 20),
        child: ExpansionTile(
          title: const Text('Збережені бекінги'),
          subtitle: Text(
            loadingSavedArrangements
                ? 'Завантажую бібліотеку…'
                : '${savedArrangements.length} послідовностей',
          ),
          leading: const Icon(Icons.library_music),
          children: [
            if (savedArrangements.isEmpty && !loadingSavedArrangements)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Тут з’являться збережені музичні послідовності.'),
              ),
            for (final saved in savedArrangements)
              ListTile(
                title: Text(saved.name),
                subtitle: Text(
                  '${saved.sourceChords.isEmpty ? 'Без початкових акордів' : saved.sourceChords.join(' – ')} · ${saved.bpm} BPM · ${saved.notes.length} подій',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _restoreArrangement(saved),
                trailing: IconButton(
                  tooltip: 'Видалити послідовність',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteSavedArrangement(saved),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _importArrangementSequence,
                  icon: const Icon(Icons.input),
                  label: const Text('Імпортувати JSON'),
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _trackRow(ArrangementTrack track) {
    final isMuted = muted[track.id] ?? track.muted;
    final isSolo = solo[track.id] ?? track.solo;
    final level = trackVolumes[track.id] ?? track.volume;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  track.name,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              IconButton(
                tooltip: isMuted ? 'Увімкнути' : 'Mute',
                visualDensity: VisualDensity.compact,
                onPressed: () => updateTrackMix(track.id, mute: !isMuted),
                icon: Icon(isMuted ? Icons.volume_off : Icons.volume_up),
              ),
              IconButton(
                tooltip: isSolo ? 'Вимкнути Solo' : 'Слухати лише цю доріжку',
                visualDensity: VisualDensity.compact,
                onPressed: () => updateTrackMix(track.id, isSolo: !isSolo),
                icon: Icon(
                  isSolo ? Icons.headphones : Icons.headphones_outlined,
                  color: isSolo ? Theme.of(context).colorScheme.primary : null,
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '${(level * 100).round()}%',
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          Slider(
            value: level,
            min: 0,
            max: 1,
            divisions: 20,
            onChanged: (value) => updateTrackVolume(track.id, value),
            onChangeEnd: (_) => commitTrackVolumeChange(),
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }

  Widget fretboardView() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('Гітарний гриф', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 4),
      const Text(
        'Повний гриф у стандартному строї. Увімкни гаму, щоб побачити її ступені, або залиш усі ноти для вільного дослідження.',
      ),
      const SizedBox(height: 14),
      _sectionCard(
        title: 'Налаштування грифа',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Підсвічувати вибрану гаму'),
              value: showScaleOnly,
              onChanged: (value) => setState(() => showScaleOnly = value),
            ),
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: DropdownButtonFormField<int>(
                    initialValue: root,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Тоніка'),
                    items: List.generate(
                      12,
                      (index) => DropdownMenuItem(
                        value: index,
                        child: Text(roots[index]),
                      ),
                    ),
                    onChanged: (value) {
                      setState(() => root = value ?? 9);
                      invalidateArrangement();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<MusicalScale>(
                    initialValue: scale,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Гама'),
                    items: MusicalScale.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(
                              ScaleDefinition.labels[value]!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => scale = value);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      Text(
        'Натискай на ноти, щоб почути їх. Коренева нота позначена окремим кольором.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 10),
      FretboardView(
        frets: 17,
        cellWidth: 54,
        cellHeight: 48,
        showAllNotes: !showScaleOnly,
        showMutedNotes: showScaleOnly,
        highlightPitchClasses: showScaleOnly
            ? {
                ...ScaleDefinition.pitchClasses(
                  root,
                  scale,
                  descending: scale == MusicalScale.melodicMinor,
                ),
              }
            : null,
        rootPitchClass: root,
        controller: fretboardScroll,
        onNoteTap: (midi) => unawaited(audio.auditionNote(midi)),
      ),
      const SizedBox(height: 8),
      Text(
        'Підказка: на грифі показано 18 позицій — від відкритих струн до 17-го ладу. Проведи горизонтально, щоб переглянути крайні позиції на вузькому екрані.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );

  Widget learningView() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        'Куточок навчання',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 4),
      const Text(
        'Короткі пояснення допоможуть зрозуміти, що саме змінює генератор і як зібрати акомпанемент під власну пісню.',
      ),
      const SizedBox(height: 16),
      _sectionCard(
        title: '1. Гармонічна послідовність',
        child: const Text(
          'Акорди задають гармонічний маршрут композиції. Спробуй Am – F – C – G: чотири акорди створюють завершений цикл, який можна повторювати. Заміна одного акорду змінює настрій усієї партії.',
        ),
      ),
      _sectionCard(
        title: '2. Темп і розмір',
        child: const Text(
          'BPM показує кількість чвертних долей за хвилину. 4/4 часто використовують у рок- і попмузиці, 3/4 — у вальсовому русі, а 6/8 — у складеному пульсі з двома великими долями, кожна з трьох восьмих.',
        ),
      ),
      _sectionCard(
        title: '3. Ролі доріжок',
        child: const Text(
          'Ударні тримають пульс, бас підкреслює корінь акорду та його опорні ступені, гармонія задає акордову фактуру, а верхня мелодична партія додає рух. Mute вимикає партію, Solo залишає її одну.',
        ),
      ),
      _sectionCard(
        title: '4. Пошук власного звучання',
        child: const Text(
          'Почни з простого стилю та двох тактів на акорд. Потім спробуй змінити темп, прибрати одну доріжку або змінити її гучність. Так легше почути, яка саме частина створює потрібний характер.',
        ),
      ),
      FilledButton.tonalIcon(
        onPressed: () => setState(() => tab = 0),
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Повернутися до генератора'),
      ),
    ],
  );

  Widget audioView() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        'Звукова лабораторія',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 4),
      const Text(
        'Перевір відгук аудіовиходу окремими нотами. Генератор використовує синхронний багатоголосий рушій, а не один довгий WAV-буфер.',
      ),
      const SizedBox(height: 16),
      _sectionCard(
        title: 'SoundFont — реальні інструменти',
        subtitle:
            'Завантаж SF2 або SF3 і признач окремий тембр басу, гармонії та мелодії. Ударні поки залишаються процедурними.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    soundFontFilename ?? 'SoundFont ще не завантажено',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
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
              const SizedBox(height: 10),
              for (final track in const [
                (id: 'bass', label: 'Бас'),
                (id: 'harmony', label: 'Гармонія'),
                (id: 'melody', label: 'Мелодія'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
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
                    onChanged: (preset) =>
                        selectSoundFontPreset(track.id, preset),
                  ),
                ),
            ],
          ],
        ),
      ),
      _sectionCard(
        title: 'Тестові ноти',
        subtitle:
            'Кожна нота запускається як окремий голос на спільному аудіорушії.',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final note in const [
              (name: 'C4', midi: 60),
              (name: 'E4', midi: 64),
              (name: 'G4', midi: 67),
              (name: 'A4', midi: 69),
              (name: 'C5', midi: 72),
            ])
              OutlinedButton(
                onPressed: () => unawaited(audio.auditionNote(note.midi)),
                child: Text(note.name),
              ),
          ],
        ),
      ),
      _sectionCard(
        title: 'Вихідний рівень',
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(child: Text('Master volume')),
                Text('${(volume * 100).round()}%'),
              ],
            ),
            Slider(
              value: volume,
              min: 0,
              max: 1,
              divisions: 20,
              onChanged: updateMasterVolume,
            ),
          ],
        ),
      ),
      const Text(
        'Якщо звук тріщить або переривається, перевір навантаження браузера та аудіопристрій. У SoLoud 4.1 Web використовується сумісний однопотоковий WASM-шлях без вимоги COOP/COEP; важке навантаження UI все ще може впливати на звук. Пізніше можна перейти на AudioWorklet після оновлення рушія та перевірки хостингу.',
      ),
    ],
  );
}
