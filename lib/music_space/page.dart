import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'soundfont_bank.dart' show Preset;

import '../music/music.dart';
import '../shared/palette.dart';
import 'arrangement.dart';
import 'audio_backend.dart';
import 'arrangement_store.dart';
import 'engine.dart';
import 'fretboard.dart';
import 'generator.dart';
import 'arrangement_timeline.dart';
import 'fretboard_workspace.dart';
import 'fretboard_orientation_stub.dart'
    if (dart.library.js_interop) 'fretboard_orientation_web.dart' as orientation;
import 'modular_workspace.dart';
import 'harmony_editor.dart';
import 'mixer_workspace.dart';
import 'arrangement_library.dart';
import 'song_project.dart';
import 'harmony_generator.dart';
import 'song_structure_timeline.dart';
import 'song_structure_generator.dart';
import 'seeded_random.dart';
import 'piano_roll.dart';

class MusicWorkspacePage extends StatefulWidget {
  const MusicWorkspacePage({super.key});

  @override
  State<MusicWorkspacePage> createState() => _MusicWorkspacePageState();
}

class _MusicWorkspacePageState extends State<MusicWorkspacePage> {
  final progression = TextEditingController(text: 'Am F C G');
  final workspaceFretboardScroll = ScrollController();
  late final ArrangementAudioBackend audio;
  StreamSubscription<String>? _audioFailureSubscription;
  final ArrangementStore arrangementStore = ArrangementStore();
  List<MusicArrangement> savedArrangements = [];
  bool loadingSavedArrangements = false;
  Timer? _positionTimer;

  int bpm = 120;
  int meter = 4;
  int meterDenominator = 4;
  int root = 9;
  int resumeTick = 0;
  int playheadTick = 0;
  final ValueNotifier<int> _playheadPosition = ValueNotifier<int>(0);
  bool playing = false;
  bool _seeking = false;
  final ValueNotifier<bool> _playingState = ValueNotifier<bool>(false);

  void _setPlaying(bool value) {
    playing = value;
    _playingState.value = value;
  }
  bool looping = true;
  bool minorMode = true;
  bool automaticKey = false;
  bool chordsConfirmed = false;
  bool chordsEverConfirmed = false;
  bool hasGeneratedHarmony = false;
  bool showLikelyKey = true;
  bool arrangementDirty = true;
  double fretboardZoom = 1;
  bool _fretboardSoundEnabled = true;
  bool _showFretboard = false;
  List<KeyCandidate> keyCandidates = [];
  bool showScaleOnly = true;
  bool showChordShape = false;
  int selectedChordIndex = 0;
  bool generating = false;
  int _partSeed = 0;
  bool loadingSoundFont = false;
  String? soundFontFilename;
  final Map<String, Preset?> selectedPresets = {};
  double volume = .8;
  final ValueNotifier<double> _masterVolume = ValueNotifier<double>(.8);
  BackingStyle style = BackingStyle.acoustic;
  MusicalScale scale = MusicalScale.minorPentatonic;
  late List<SongSection> songSections;
  MusicArrangement? arrangement;
  BackingProject? backingProject;
  String? error;
  String? _audioError;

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
    songSections = _defaultSongSections();
    _audioFailureSubscription = audio.deviceStartFailures.listen((failure) {
      if (!mounted) return;
      setState(() => _audioError = 'Не вдалося запустити аудіовихід: $failure');
    });
    // Prepare WASM/SoLoud before the user presses Play or a fretboard note.
    // Actual device startup remains tied to that user interaction.
    unawaited(_prepareAudioEngine());
    unawaited(_loadSavedArrangements());
    unawaited(audio.setMasterVolume(volume));
  }

  Future<void> _prepareAudioEngine() async {
    try {
      await audio.prepare();
      if (mounted) setState(() => _audioError = null);
    } catch (exception) {
      if (mounted) {
        setState(() => _audioError = 'Не вдалося підготувати аудіорушій: $exception');
      }
    }
  }

  void _startPositionUpdates() {
    if (_positionTimer != null) return;
    _positionTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final current = arrangement;
      if (!mounted || !playing || current == null || _seeking) return;
      final position = audio.positionTick;
      if (!audio.isPlaying) {
        _stopPositionUpdates();
        _setPlaying(false);
        resumeTick = current.loopStartTick;
        playheadTick = current.loopEndTick;
        _playheadPosition.value = current.loopEndTick;
      } else if (position != playheadTick) {
        playheadTick = position;
        _playheadPosition.value = position;
      }
    });
  }

  void _stopPositionUpdates() {
    _positionTimer?.cancel();
    _positionTimer = null;
  }

  @override
  void dispose() {
    _stopPositionUpdates();
    final failureSubscription = _audioFailureSubscription;
    if (failureSubscription != null) {
      unawaited(failureSubscription.cancel());
    }
    unawaited(audio.dispose());
    progression.dispose();
    workspaceFretboardScroll.dispose();
    _playheadPosition.dispose();
    _fretboardOffset.dispose();
    _masterVolume.dispose();
    _playingState.dispose();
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
    if (current == null || arrangementDirty) return;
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
      final project = backingProject;
      final savedProject = project != null && project.id == saved.id
          ? BackingProject(
              id: project.id,
              name: name,
              arrangement: saved,
              sections: songSections,
              genrePresetId: style.name,
              seed: project.seed,
              generatorVersion: project.generatorVersion,
              keyContext: project.keyContext,
            )
          : null;
      if (savedProject != null)
        await arrangementStore.saveProject(savedProject);
      if (!mounted) return;
      setState(() {
        arrangement = saved;
        if (savedProject != null) backingProject = savedProject;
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

  void _restoreArrangement(MusicArrangement saved, {bool loadProject = true}) {
    unawaited(stopPlayback());
    final chordText = saved.sourceChords.join(' ');
    progression.text = chordText;
    final styleName = saved.generatorStyle;
    final matchingStyles = BackingStyle.values
        .where((value) => value.name == styleName)
        .toList(growable: false);
    setState(() {
      arrangement = saved;
      backingProject = null;
      arrangementDirty = false;
      chordsConfirmed = saved.sourceChords.isNotEmpty;
      chordsEverConfirmed = saved.sourceChords.isNotEmpty;
      bpm = saved.bpm;
      meter = saved.meterNumerator;
      meterDenominator = saved.meterDenominator;
      songSections = _defaultSongSections();
      if (saved.keyRoot != null) root = saved.keyRoot!;
      if (saved.keyMode != null) {
        minorMode = saved.keyMode == MusicalMode.minor;
        scale = _scaleForGenre();
      }
      if (matchingStyles.isNotEmpty) style = matchingStyles.first;
      scale = _scaleForGenre();
      for (final track in saved.tracks) {
        muted[track.id] = track.muted;
        solo[track.id] = track.solo;
        trackVolumes[track.id] = track.volume;
      }
      resumeTick = saved.loopStartTick;
      playheadTick = saved.loopStartTick;
      _playheadPosition.value = saved.loopStartTick;
      _setPlaying(false);
      error = null;
    });
    if (loadProject) unawaited(_loadSongProject(saved.id));
  }

  Future<void> _loadSongProject(String id) async {
    try {
      final project = await arrangementStore.loadProject(id);
      if (!mounted || project == null || arrangement?.id != id) return;
      setState(() {
        backingProject = project;
        songSections = project.sections;
        _partSeed = project.seed;
        _structureSeed = project.seed;
        scale = project.keyContext?.scale ?? scale;
        minorMode = project.keyContext?.mode == MusicalMode.minor;
      });
    } catch (_) {
      // An arrangement remains usable even if an older project sidecar is absent.
    }
  }

  Future<void> _deleteSavedArrangement(MusicArrangement saved) async {
    await arrangementStore.delete(saved.id);
    await arrangementStore.deleteProject(saved.id);
    if (!mounted) return;
    setState(() {
      savedArrangements.removeWhere((item) => item.id == saved.id);
    });
  }

  Future<void> _copyArrangementSequence() async {
    final current = arrangement;
    if (current == null) return;
    await Clipboard.setData(
      ClipboardData(
        text: backingProject == null
            ? ArrangementSequenceCodec.encode(current)
            : BackingProjectCodec.encode(backingProject!),
      ),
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
      BackingProject? importedProject;
      MusicArrangement imported;
      try {
        importedProject = BackingProjectCodec.decode(source);
        imported = importedProject.arrangement;
      } on FormatException {
        imported = ArrangementSequenceCodec.decode(source);
      }
      await stopPlayback();
      if (!mounted) return;
      _restoreArrangement(imported, loadProject: importedProject == null);
      final project = importedProject;
      if (project != null) {
        setState(() {
          backingProject = project;
          songSections = project.sections;
          _partSeed = project.seed;
          _structureSeed = project.seed;
          scale = project.keyContext?.scale ?? scale;
          minorMode = project.keyContext?.mode == MusicalMode.minor;
        });
      }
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

  List<HarmonyEvent> _makeHarmony(
    List<String> tokens,
    int bars,
    String prefix, {
    HarmonyOrigin origin = HarmonyOrigin.manual,
  }) {
    if (tokens.isEmpty || bars < 1) return const [];
    final totalTicks =
        bars * (defaultTicksPerQuarter * 4 * meter ~/ meterDenominator);
    final events = <HarmonyEvent>[];
    for (var index = 0; index < tokens.length; index++) {
      if (Chord.parse(tokens[index]) == null) continue;
      final start = index * totalTicks ~/ tokens.length;
      final end = (index + 1) * totalTicks ~/ tokens.length;
      events.add(
        HarmonyEvent(
          id: '${prefix}_h$index',
          chord: Chord.parse(tokens[index])!.label,
          startTick: start,
          durationTicks: end - start,
          origin: origin,
        ),
      );
    }
    return events;
  }

  List<SongSection> _defaultSongSections() {
    const templates = [
      (
        id: 'intro',
        name: 'Інтро',
        role: SongSectionRole.intro,
        energy: .28,
        tension: .18,
      ),
      (
        id: 'verse_1',
        name: 'Куплет 1',
        role: SongSectionRole.verse,
        energy: .42,
        tension: .3,
      ),
      (
        id: 'pre_chorus',
        name: 'Перехід',
        role: SongSectionRole.preChorus,
        energy: .62,
        tension: .62,
      ),
      (
        id: 'chorus_1',
        name: 'Приспів 1',
        role: SongSectionRole.chorus,
        energy: .9,
        tension: .72,
      ),
      (
        id: 'verse_2',
        name: 'Куплет 2',
        role: SongSectionRole.verse,
        energy: .5,
        tension: .34,
      ),
      (
        id: 'pre_chorus_2',
        name: 'Перехід 2',
        role: SongSectionRole.preChorus,
        energy: .68,
        tension: .66,
      ),
      (
        id: 'chorus_2',
        name: 'Приспів 2',
        role: SongSectionRole.chorus,
        energy: .92,
        tension: .74,
      ),
      (
        id: 'bridge',
        name: 'Брідж',
        role: SongSectionRole.bridge,
        energy: .55,
        tension: .82,
      ),
      (
        id: 'instrumental',
        name: 'Інструментал',
        role: SongSectionRole.instrumental,
        energy: .7,
        tension: .48,
      ),
      (
        id: 'final_chorus',
        name: 'Фінальний приспів',
        role: SongSectionRole.finalChorus,
        energy: 1,
        tension: .9,
      ),
      (
        id: 'outro',
        name: 'Аутро',
        role: SongSectionRole.outro,
        energy: .22,
        tension: .12,
      ),
    ];
    return [
      for (final item in templates)
        SongSection(
          id: item.id,
          name: item.name,
          role: item.role,
          profile: SectionGenerationProfile(
            energy: item.energy.toDouble(),
            density: item.energy.toDouble(),
            tension: item.tension.toDouble(),
          ),
          segments: [
            MusicalSegment(
              id: '${item.id}_segment',
              name: item.name,
              durationBars: 4,
              harmony: _makeHarmony(
                chordTokens,
                4,
                item.id,
                origin: HarmonyOrigin.automatic,
              ),
            ),
          ],
        ),
    ];
  }

  List<SongSection> _refreshAutomaticSectionHarmony() => [
    for (final section in songSections)
      SongSection(
        id: section.id,
        name: section.name,
        role: section.role,
        profile: section.profile,
        segments: [
          for (final segment in section.segments)
            segment.harmony.every(
                  (event) => event.origin == HarmonyOrigin.automatic,
                )
                ? MusicalSegment(
                    id: segment.id,
                    name: segment.name,
                    durationBars: segment.durationBars,
                    harmony: _makeHarmony(
                      chordTokens,
                      segment.durationBars,
                      segment.id,
                      origin: HarmonyOrigin.automatic,
                    ),
                    partStates: segment.partStates,
                  )
                : segment,
        ],
      ),
  ];

  List<SongSection> _rescaleSectionHarmony() => [
    for (final section in songSections)
      SongSection(
        id: section.id,
        name: section.name,
        role: section.role,
        profile: section.profile,
        segments: [
          for (final segment in section.segments)
            MusicalSegment(
              id: segment.id,
              name: segment.name,
              durationBars: segment.durationBars,
              harmony: _makeHarmony(
                segment.harmony.map((event) => event.chord).toList(),
                segment.durationBars,
                segment.id,
                origin: segment.harmony.isEmpty
                    ? HarmonyOrigin.automatic
                    : segment.harmony.first.origin,
              ),
              partStates: segment.partStates,
            ),
        ],
      ),
  ];

  void _moveSongSection(String id, int offset) {
    final sections = songSections.toList();
    final index = sections.indexWhere((section) => section.id == id);
    final destination = index + offset;
    if (index < 0 || destination < 0 || destination >= sections.length) return;
    final section = sections.removeAt(index);
    sections.insert(destination, section);
    setState(() => songSections = sections);
    invalidateArrangement();
  }

  Future<void> _addSongSection() async {
    final section = SongSection(
      id: 'section_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Нова секція',
      role: SongSectionRole.custom,
      profile: const SectionGenerationProfile(
        energy: .5,
        density: .5,
        tension: .4,
      ),
      segments: [
        MusicalSegment(
          id: 'segment_${DateTime.now().microsecondsSinceEpoch}',
          name: 'Основна частина',
          durationBars: 4,
          harmony: _makeHarmony(
            chordTokens,
            4,
            'new_section',
            origin: HarmonyOrigin.automatic,
          ),
        ),
      ],
    );
    setState(() => songSections = [...songSections, section]);
    invalidateArrangement();
    await _editSongSection(section);
  }

  Future<void> _editSongSection(SongSection source) async {
    final name = TextEditingController(text: source.name);
    final segment = source.segments.first;
    final bars = TextEditingController(text: segment.durationBars.toString());
    final harmony = TextEditingController(
      text: segment.harmony.map((event) => event.chord).join(' '),
    );
    var role = source.role;
    var energy = source.profile.energy ?? .5;
    var density = source.profile.density ?? .5;
    var tension = source.profile.tension ?? .4;
    var melodicMotion = source.profile.melodicMotion ?? MelodicMotion.balanced;
    var registerShift = source.profile.registerShift ?? 0;
    final edited = await showDialog<SongSection>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('Параметри секції'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Назва секції',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<SongSectionRole>(
                    initialValue: role,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Тип секції'),
                    items: SongSectionRole.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(SongStructureTimeline.roleLabel(value)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => refresh(() => role = value ?? role),
                  ),
                  TextField(
                    controller: bars,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Тривалість (такти)',
                    ),
                  ),
                  TextField(
                    controller: harmony,
                    decoration: const InputDecoration(
                      labelText: 'Гармонія · акорди через пробіл',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<MelodicMotion>(
                    initialValue: melodicMotion,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Рух мелодії'),
                    items: MelodicMotion.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(switch (value) {
                              MelodicMotion.balanced => 'Збалансований',
                              MelodicMotion.ascending => 'Висхідний',
                              MelodicMotion.descending => 'Низхідний',
                              MelodicMotion.arch => 'Арка',
                              MelodicMotion.sparse => 'Розріджений',
                              MelodicMotion.leaping => 'Стрибками',
                            }),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        refresh(() => melodicMotion = value ?? melodicMotion),
                  ),
                  const SizedBox(height: 8),
                  Text('Зсув регістру: $registerShift півтонів'),
                  Slider(
                    value: registerShift.toDouble(),
                    min: -12,
                    max: 12,
                    divisions: 24,
                    onChanged: (value) =>
                        refresh(() => registerShift = value.round()),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Енергія: ${(energy * 100).round()}%'),
                      Slider(
                        value: energy,
                        onChanged: (value) => refresh(() => energy = value),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Щільність: ${(density * 100).round()}%'),
                      Slider(
                        value: density,
                        onChanged: (value) => refresh(() => density = value),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Напруга: ${(tension * 100).round()}%'),
                      Slider(
                        value: tension,
                        onChanged: (value) => refresh(() => tension = value),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Скасувати'),
            ),
            FilledButton(
              onPressed: () {
                final duration = int.tryParse(bars.text.trim());
                final tokens = harmony.text
                    .trim()
                    .split(RegExp(r'\s+'))
                    .where((token) => token.isNotEmpty)
                    .toList();
                if (name.text.trim().isEmpty ||
                    duration == null ||
                    duration < 1 ||
                    duration > 128 ||
                    tokens.isEmpty ||
                    tokens.any((token) => Chord.parse(token) == null))
                  return;
                final updated = SongSection(
                  id: source.id,
                  name: name.text.trim(),
                  role: role,
                  profile: SectionGenerationProfile(
                    energy: energy,
                    density: density,
                    tension: tension,
                    registerShift: registerShift,
                    melodicMotion: melodicMotion,
                  ),
                  segments: [
                    MusicalSegment(
                      id: segment.id,
                      name: name.text.trim(),
                      durationBars: duration,
                      harmony: _makeHarmony(tokens, duration, source.id),
                      partStates: segment.partStates,
                    ),
                  ],
                );
                Navigator.pop(dialogContext, updated);
              },
              child: const Text('Зберегти'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    bars.dispose();
    harmony.dispose();
    if (edited == null || !mounted) return;
    setState(
      () => songSections = _markPartStatesStale([
        for (final section in songSections)
          if (section.id == source.id) edited else section,
      ]),
    );
    invalidateArrangement();
  }

  void _removeSongSection(String id) {
    if (songSections.length <= 1) return;
    setState(
      () => songSections = songSections
          .where((section) => section.id != id)
          .toList(),
    );
    invalidateArrangement();
  }

  static const _generatedTrackIds = [
    'percussion',
    'bass',
    'harmony',
    'melody',
  ];

  int _partSeedFor(int projectSeed, String segmentId, String trackId) =>
      SeededRandom(projectSeed)
          .fork('segment:$segmentId')
          .deriveSeed('track:$trackId');

  int _segmentSeedFor(int projectSeed, String segmentId) =>
      SeededRandom(projectSeed).deriveSeed('segment:$segmentId');

  PartGenerationState? _partStateFor(
    List<PartGenerationState> states,
    String trackId,
  ) {
    for (final state in states) {
      if (state.trackId == trackId) return state;
    }
    return null;
  }

  List<SongSection> _sectionsWithPartSeeds(
    List<SongSection> sections,
    int projectSeed,
  ) => [
    for (final section in sections)
      SongSection(
        id: section.id,
        name: section.name,
        role: section.role,
        profile: section.profile,
        segments: [
          for (final segment in section.segments)
            MusicalSegment(
              id: segment.id,
              name: segment.name,
              durationBars: segment.durationBars,
              harmony: segment.harmony,
              partStates: [
                for (final trackId in _generatedTrackIds)
                  _initialPartState(segment, projectSeed, trackId),
              ],
            ),
        ],
      ),
  ];

  PartGenerationState _initialPartState(
    MusicalSegment segment,
    int projectSeed,
    String trackId,
  ) {
    final existing = _partStateFor(segment.partStates, trackId);
    return PartGenerationState(
      trackId: trackId,
      seed: existing?.locked == true
          ? existing!.seed
          : _partSeedFor(projectSeed, segment.id, trackId),
      generatorVersion: '2',
      locked: existing?.locked ?? false,
      stale: false,
    );
  }

  MusicalSegment _segmentWithRerolledPart(
    MusicalSegment segment,
    int projectSeed,
    String trackId,
    int rerollNonce,
    String generatorVersion,
  ) {
    final oldState = _partStateFor(segment.partStates, trackId);
    if (oldState?.locked == true) {
      throw StateError('Партія «$trackId» заблокована.');
    }
    final oldSeed =
        oldState?.seed ?? _partSeedFor(projectSeed, segment.id, trackId);
    final nextSeed = SeededRandom(oldSeed).deriveSeed('reroll:$rerollNonce');
    return MusicalSegment(
      id: segment.id,
      name: segment.name,
      durationBars: segment.durationBars,
      harmony: segment.harmony,
      partStates: [
        for (final state in segment.partStates)
          if (state.trackId != trackId) state,
        PartGenerationState(
          trackId: trackId,
          seed: nextSeed,
          generatorVersion: generatorVersion,
        ),
      ],
    );
  }

  MusicArrangement _generateFullSongArrangement({
    required List<SongSection> sections,
    required List<Chord> fallbackChords,
    required int activeRoot,
    required MusicalMode activeMode,
    required MusicalScale activeScale,
    required int seed,
  }) {
    final allNotes = <ArrangementNote>[];
    MusicArrangement? template;
    var offset = 0;
    final barTicks = defaultTicksPerQuarter * 4 * meter ~/ meterDenominator;
    for (final section in sections) {
      for (final segment in section.segments) {
        final sectionChords = <Chord>[];
        for (var bar = 0; bar < segment.durationBars; bar++) {
          final tick = bar * barTicks;
          HarmonyEvent? event;
          for (final candidate in segment.harmony) {
            if (candidate.startTick <= tick &&
                candidate.startTick + candidate.durationTicks > tick) {
              event = candidate;
              break;
            }
          }
          final chord = event == null ? null : Chord.parse(event.chord);
          sectionChords.add(
            chord ?? fallbackChords[bar % fallbackChords.length],
          );
        }
        final generated = GenrePatternGenerator.generate(
          id: 'segment_${segment.id}',
          songId: 'preview',
          name: segment.name,
          chords: sectionChords,
          bpm: bpm,
          beatsPerBar: meter,
          meterDenominator: meterDenominator,
          barsPerChord: 1,
          style: style,
          keyRoot: activeRoot,
          keyMode: activeMode,
          keyScale: activeScale,
          profile: section.profile,
          seed: _segmentSeedFor(seed, segment.id),
          trackSeeds: {
            for (final trackId in _generatedTrackIds)
              trackId: _partStateFor(segment.partStates, trackId)?.seed ??
                  _partSeedFor(seed, segment.id, trackId),
          },
        );
        template ??= generated;
        allNotes.addAll(
          generated.notes.map(
            (note) => ArrangementNote(
              id: '${segment.id}_${note.id}',
              trackId: note.trackId,
              startTick: note.startTick + offset,
              durationTicks: note.durationTicks,
              midi: note.midi,
              velocity: note.velocity,
            ),
          ),
        );
        offset += generated.loopEndTick;
      }
    }
    final base = template!;
    return MusicArrangement(
      id: 'song_${DateTime.now().microsecondsSinceEpoch}',
      songId: 'preview',
      name: 'Повна композиція',
      bpm: bpm,
      meterNumerator: meter,
      meterDenominator: meterDenominator,
      ticksPerQuarter: base.ticksPerQuarter,
      loopStartTick: 0,
      loopEndTick: offset,
      keyRoot: activeRoot,
      keyMode: activeMode,
      sourceChords: fallbackChords
          .map((chord) => chord.label)
          .toList(growable: false),
      generatorStyle: style.name,
      barsPerChord: 1,
      tracks: _applyMix(base.tracks),
      notes: allNotes,
    );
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
          scale = _scaleForGenre();
        }
      });
    } on FormatException {
      if (mounted) setState(() => keyCandidates = []);
    }
  }

  MusicalScale _scaleForGenre([MusicalMode? mode]) {
    final isMinor = mode == null ? minorMode : mode == MusicalMode.minor;
    return switch (style) {
      BackingStyle.blues => MusicalScale.blues,
      BackingStyle.rock => MusicalScale.minorPentatonic,
      BackingStyle.ballad =>
        isMinor ? MusicalScale.naturalMinor : MusicalScale.major,
      BackingStyle.acoustic =>
        isMinor ? MusicalScale.minorPentatonic : MusicalScale.majorPentatonic,
    };
  }

  List<String> get chordTokens => progression.text
      .replaceAll(',', ' ')
      .replaceAll('|', ' ')
      .split(RegExp(r'\s+'))
      .where((value) => value.isNotEmpty)
      .toList(growable: false);

  List<String> get projectChordTokens {
    final chords = <String>{};
    for (final section in songSections) {
      for (final segment in section.segments) {
        for (final event in segment.harmony) {
          chords.add(event.chord);
        }
      }
    }
    if (chords.isEmpty) chords.addAll(chordTokens);
    return chords.toList(growable: false);
  }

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
      _setPlaying(false);
      resumeTick = audio.positionTick;
    });
  }

  List<SongSection> _markPartStatesStale(List<SongSection> sections) => [
    for (final section in sections)
      SongSection(
        id: section.id,
        name: section.name,
        role: section.role,
        profile: section.profile,
        segments: [
          for (final segment in section.segments)
            MusicalSegment(
              id: segment.id,
              name: segment.name,
              durationBars: segment.durationBars,
              harmony: segment.harmony,
              partStates: [
                for (final state in segment.partStates)
                  PartGenerationState(
                    trackId: state.trackId,
                    seed: state.seed,
                    generatorVersion: state.generatorVersion,
                    locked: state.locked,
                    stale: true,
                    sourceFingerprint: state.sourceFingerprint,
                  ),
              ],
            ),
        ],
      ),
  ];

  void _markChordsDirty() {
    songSections = _markPartStatesStale(songSections);
    final needsRefresh = chordsConfirmed || !arrangementDirty || error != null;
    chordsConfirmed = false;
    if (needsRefresh) {
      error = null;
      invalidateArrangement();
    }
    // The project overview and harmony chips are derived from the controller.
    // Rebuild even when the arrangement was already dirty.
    if (mounted) setState(() {});
  }

  void confirmChords() {
    if (playing) unawaited(stopPlayback());
    try {
      final chords = BackingTrackEngine.parseProgression(progression.text);
      final candidates = MusicalKeyDetector.detectChords(chords);
      final best = candidates.isEmpty ? null : candidates.first;
      final keyChanged = automaticKey &&
          best != null &&
          (root != best.root || minorMode != (best.mode == MusicalMode.minor));
      setState(() {
        final refreshedSections = _refreshAutomaticSectionHarmony();
        songSections = keyChanged
            ? _markPartStatesStale(refreshedSections)
            : refreshedSections;
        chordsConfirmed = true;
        chordsEverConfirmed = true;
        arrangementDirty = true;
        keyCandidates = candidates;
        selectedChordIndex = selectedChordIndex
            .clamp(0, chords.length - 1)
            .toInt();
        error = null;
        if (automaticKey && best != null) {
          root = best.root;
          minorMode = best.mode == MusicalMode.minor;
          scale = _scaleForGenre();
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
      songSections = _markPartStatesStale(songSections);
    });
    invalidateArrangement();
  }

  Future<void> stopPlayback() async {
    _stopPositionUpdates();
    await audio.stop();
    if (!mounted) return;
    _setPlaying(false);
    resumeTick = arrangement?.loopStartTick ?? 0;
    playheadTick = resumeTick;
    _playheadPosition.value = resumeTick;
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
      songSections = _markPartStatesStale(songSections);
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
      final generationScale = _scaleForGenre(activeMode);
      final generationSeed = ++_partSeed;
      final generatedSections = _sectionsWithPartSeeds(
        songSections,
        generationSeed,
      );
      final generated = _generateFullSongArrangement(
        sections: generatedSections,
        fallbackChords: chords,
        activeRoot: activeRoot,
        activeMode: activeMode,
        activeScale: generationScale,
        seed: generationSeed,
      );
      final mixed = generated;
      if (!mounted) return;
      setState(() {
        arrangement = mixed;
        songSections = generatedSections;
        backingProject = BackingProject(
          id: mixed.id,
          name: mixed.name,
          arrangement: mixed,
          sections: List<SongSection>.unmodifiable(songSections),
          genrePresetId: style.name,
          seed: generationSeed,
          generatorVersion: '2',
          keyContext: KeyContext(
            root: activeRoot,
            scale: generationScale,
            modeOverride: activeMode,
          ),
        );
        arrangementDirty = false;
        keyCandidates = detected;
        if (automaticKey && detectedKey != null) {
          root = activeRoot;
          minorMode = activeMode == MusicalMode.minor;
          scale = generationScale;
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

  Future<void> regeneratePart(String trackId) async {
    final current = arrangement;
    final project = backingProject;
    if (current == null ||
        project == null ||
        !_generatedTrackIds.contains(trackId) ||
        !current.tracks.any((track) => track.id == trackId)) {
      return;
    }
    await stopPlayback();
    if (!mounted) return;
    setState(() {
      generating = true;
      error = null;
    });
    try {
      final fallbackChords = BackingTrackEngine.parseProgression(
        progression.text,
      );
      if (fallbackChords.isEmpty) {
        throw StateError('Немає акордів для перегенерації.');
      }

      final rerollNonce = ++_partSeed;
      final updatedSections = [
        for (final section in project.sections)
          SongSection(
            id: section.id,
            name: section.name,
            role: section.role,
            profile: section.profile,
            segments: [
              for (final segment in section.segments)
                _segmentWithRerolledPart(
                  segment,
                  project.seed,
                  trackId,
                  rerollNonce,
                  '2',
                ),
            ],
          ),
      ];

      final allPartNotes = <ArrangementNote>[];
      var offset = 0;
      for (final section in updatedSections) {
        for (final segment in section.segments) {
          final segmentChords = <Chord>[];
          for (var bar = 0; bar < segment.durationBars; bar++) {
            final tick = bar * current.ticksPerBar;
            HarmonyEvent? event;
            for (final candidate in segment.harmony) {
              if (candidate.startTick <= tick &&
                  candidate.startTick + candidate.durationTicks > tick) {
                event = candidate;
                break;
              }
            }
            final chord = event == null ? null : Chord.parse(event.chord);
            segmentChords.add(
              chord ?? fallbackChords[bar % fallbackChords.length],
            );
          }
          final generated = GenrePatternGenerator.generate(
            id: 'segment_${segment.id}',
            songId: current.songId,
            name: segment.name,
            chords: segmentChords,
            bpm: current.bpm,
            beatsPerBar: current.meterNumerator,
            meterDenominator: current.meterDenominator,
            barsPerChord: 1,
            style: style,
            keyRoot: current.keyRoot,
            keyMode: current.keyMode,
            keyScale: project.keyContext?.scale ?? _scaleForGenre(),
            profile: section.profile,
            seed: _segmentSeedFor(project.seed, segment.id),
            trackSeeds: {
              for (final state in segment.partStates) state.trackId: state.seed,
            },
          );
          allPartNotes.addAll(
            generated.notes
                .where((note) => note.trackId == trackId)
                .map(
                  (note) => ArrangementNote(
                    id: 'regen_${trackId}_${segment.id}_${note.id}',
                    trackId: note.trackId,
                    startTick: note.startTick + offset,
                    durationTicks: note.durationTicks,
                    midi: note.midi,
                    velocity: note.velocity,
                  ),
                ),
          );
          offset += generated.loopEndTick;
        }
      }

      final updatedNotes = [
        ...current.notes.where((note) => note.trackId != trackId),
        ...allPartNotes,
      ]..sort((a, b) {
          final tick = a.startTick.compareTo(b.startTick);
          if (tick != 0) return tick;
          final track = a.trackId.compareTo(b.trackId);
          return track != 0 ? track : a.id.compareTo(b.id);
        });
      final updated = current.copyWith(notes: updatedNotes);
      if (!updated.isValid) {
        throw StateError('Згенерована партія має некоректну структуру.');
      }
      if (!mounted) return;
      setState(() {
        arrangement = updated;
        songSections = updatedSections;
        backingProject = BackingProject(
          id: project.id,
          name: project.name,
          arrangement: updated,
          sections: List<SongSection>.unmodifiable(updatedSections),
          genrePresetId: project.genrePresetId,
          seed: project.seed,
          generatorVersion: '2',
          keyContext: project.keyContext,
        );
        arrangementDirty = false;
        generating = false;
      });
    } catch (exception) {
      if (mounted) {
        setState(() {
          error = 'Не вдалося перегенерувати партію: $exception';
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

  int _tickFromProgress(MusicArrangement current, double progress) {
    final fraction = progress.clamp(0.0, 1.0);
    return (current.loopStartTick +
            fraction * (current.loopEndTick - current.loopStartTick))
        .round()
        .clamp(current.loopStartTick, current.loopEndTick - 1)
        .toInt();
  }

  Future<void> _seekToTick(int requestedTick) async {
    final current = arrangement;
    if (current == null || arrangementDirty) return;
    final target = requestedTick
        .clamp(current.loopStartTick, current.loopEndTick - 1)
        .toInt();
    _seeking = false;
    if (playing) {
      await _restartPlayback(
        updated: current,
        fromTick: target,
        useLoop: looping,
      );
    } else {
      setState(() {
        resumeTick = target;
        playheadTick = target;
        _playheadPosition.value = target;
      });
    }
  }

  Future<void> _restartPlayback({
    required MusicArrangement updated,
    required int fromTick,
    required bool useLoop,
  }) async {
    if (!mounted) return;
    _setPlaying(false);
    resumeTick = fromTick;
    playheadTick = fromTick;
    _playheadPosition.value = fromTick;
    _stopPositionUpdates();
    try {
      await audio.start(
        updated,
        looping: useLoop,
        fromTick: fromTick,
        masterVolume: volume,
      );
      if (mounted) {
        setState(() => _audioError = null);
        _setPlaying(audio.isPlaying);
        if (audio.isPlaying) _startPositionUpdates();
      }
    } catch (exception) {
      _stopPositionUpdates();
      if (mounted) {
        setState(() {
          _setPlaying(false);
          _audioError = 'Помилка аудіорушія: $exception';
        });
      }
    }
  }

  Future<void> togglePlayback() async {
    final current = arrangement;
    if (current == null || arrangementDirty) return;
    if (playing) {
      final position = await audio.pause();
      _stopPositionUpdates();
      if (!mounted) return;
      _setPlaying(false);
      resumeTick = position;
      playheadTick = position;
      _playheadPosition.value = position;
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
      if (mounted) {
        _setPlaying(audio.isPlaying);
        if (audio.isPlaying) _startPositionUpdates();
      }
    } catch (exception) {
      _stopPositionUpdates();
      if (mounted) {
        setState(() => _audioError = 'Помилка аудіорушія: $exception');
      }
    }
  }

  void updateTrackMix(
    String trackId, {
    bool? mute,
    bool? isSolo,
  }) {
    final current = arrangement;
    muted[trackId] = mute ?? muted[trackId] ?? false;
    solo[trackId] = isSolo ?? solo[trackId] ?? false;
    // Muting the currently soloed channel should not leave the whole mix silent.
    if (mute == true && solo[trackId] == true) solo[trackId] = false;
    if (current == null) return;
    final updated = current.copyWith(tracks: _applyMix(current.tracks));
    audio.setTrackMix(updated.tracks);
    arrangement = updated;
  }

  void updateTrackVolume(String trackId, double value) {
    trackVolumes[trackId] = value;
    audio.setTrackVolume(trackId, value);
  }

  Future<void> commitTrackVolumeChange() async {
    final current = arrangement;
    if (current == null) return;
    final updated = current.copyWith(tracks: _applyMix(current.tracks));
    audio.setTrackMix(updated.tracks);
    arrangement = updated;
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
    volume = value;
    _masterVolume.value = value;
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

  int _workspaceView = 0;
  int _structureSeed = 0;
  final ValueNotifier<Offset> _fretboardOffset = ValueNotifier<Offset>(
    const Offset(12, 12),
  );

  @override
  Widget build(BuildContext context) {
    final panels = switch (_workspaceView) {
      0 => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'timeline',
          title: 'Таймлайн композиції',
          child: _songStructureOverview(),
        ),
      ],
      1 => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'timeline',
          title: 'Повна звукова доріжка',
          child: _arrangementOverview(title: 'ПОВНА ЗВУКОВА ДОРІЖКА'),
        ),
        if (arrangement != null) ...[
          WorkspacePanelSpec(
            id: 'melody',
            title: 'Мелодія · Piano roll',
            child: MelodyPianoRoll(
              arrangement: arrangement,
              onEdit: (note) => _editArrangementNote(note),
            ),
          ),
          WorkspacePanelSpec(
            id: 'events',
            title: 'Музичні події',
            child: _eventEditorModule(),
          ),
        ],
      ],
      _ => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'harmony',
          title: 'Гармонія',
          child: _harmonyModule(),
        ),
        WorkspacePanelSpec(
          id: 'tonality',
          title: 'Тональність і гама',
          child: _keyModule(),
        ),
        WorkspacePanelSpec(
          id: 'rhythm',
          title: 'Ритм і характер',
          child: _rhythmModule(),
        ),
        WorkspacePanelSpec(
          id: 'mixer',
          title: 'Мікшер та інструменти',
          child: _mixerModule(),
        ),
        WorkspacePanelSpec(
          id: 'library',
          title: 'Мої бекінги',
          child: _savedModule(),
        ),
      ],
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Backing Studio'),
        actions: [
          if (MediaQuery.sizeOf(context).width < 600)
            PopupMenuButton<int>(
              tooltip: 'Розділи робочого простору',
              initialValue: _workspaceView,
              onSelected: (value) => setState(() => _workspaceView = value),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 0,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.view_timeline),
                    title: Text('Таймлайн сегментів'),
                  ),
                ),
                PopupMenuItem(
                  value: 1,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.graphic_eq),
                    title: Text('Повна звукова доріжка'),
                  ),
                ),
                PopupMenuItem(
                  value: 2,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.tune),
                    title: Text('Інструменти'),
                  ),
                ),
              ],
              icon: const Icon(Icons.more_horiz),
            )
          else ...[
            IconButton(
              tooltip: 'Таймлайн сегментів',
              onPressed: () => setState(() => _workspaceView = 0),
              icon: Icon(
                Icons.view_timeline,
                color: _workspaceView == 0
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            IconButton(
              tooltip: 'Повна звукова доріжка',
              onPressed: () => setState(() => _workspaceView = 1),
              icon: Icon(
                Icons.graphic_eq,
                color: _workspaceView == 1
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            IconButton(
              tooltip: 'Інструменти',
              onPressed: () => setState(() => _workspaceView = 2),
              icon: Icon(
                Icons.tune,
                color: _workspaceView == 2
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: VerticalDivider(width: 1),
            ),
          ],
          IconButton(
            key: const ValueKey('toggle-fretboard-visibility'),
            tooltip: _showFretboard ? 'Приховати гриф' : 'Показати гриф',
            onPressed: () => setState(() => _showFretboard = !_showFretboard),
            icon: Icon(
              _showFretboard ? Icons.visibility : Icons.visibility_off,
              color: _showFretboard
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final maxOverlayWidth = constraints.maxWidth
              .clamp(1.0, 640.0)
              .toDouble();
          final minOverlayWidth = maxOverlayWidth < 280
              ? maxOverlayWidth
              : 280.0;
          final baseOverlayWidth = (constraints.maxWidth * .82)
              .clamp(
                minOverlayWidth,
                maxOverlayWidth < 560 ? maxOverlayWidth : 560.0,
              )
              .toDouble();
          final overlayWidth = (baseOverlayWidth * fretboardZoom)
              .clamp(minOverlayWidth, maxOverlayWidth)
              .toDouble();
          // The fretboard itself uses 45 * zoom logical pixels per string.
          // Keep its real content height instead of estimating it from the
          // narrower note-cell width; the scroll view below handles short
          // viewports without a RenderFlex overflow.
          final desiredOverlayHeight = 124 + 45 * fretboardZoom * 6;
          // During browser tab switches the viewport can briefly report a
          // zero/tiny height. Never pass an inverted range to num.clamp().
          final overlayHeight = constraints.maxHeight <= 1.0
              ? constraints.maxHeight
              : desiredOverlayHeight
                    .clamp(1.0, constraints.maxHeight)
                    .toDouble();
          final maxLeft = (constraints.maxWidth - overlayWidth)
              .clamp(0.0, double.infinity)
              .toDouble();
          final maxTop = (constraints.maxHeight - overlayHeight)
              .clamp(0.0, double.infinity)
              .toDouble();
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _audioFailureBanner(),
                            _workspaceIntro(),
                            if (_workspaceView == 0) _generationPanel(),
                            ModularWorkspace(panels: panels),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_showFretboard)
                Positioned.fill(
                  child: ValueListenableBuilder<Offset>(
                    valueListenable: _fretboardOffset,
                    child: RepaintBoundary(
                      child: Material(
                        elevation: 18,
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: _fretboardModule(
                          maxLeft: maxLeft,
                          maxTop: maxTop,
                        ),
                      ),
                    ),
                    builder: (context, offset, child) => Transform.translate(
                      offset: Offset(
                        offset.dx.clamp(0.0, maxLeft).toDouble(),
                        offset.dy.clamp(0.0, maxTop).toDouble(),
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: overlayWidth,
                          height: overlayHeight,
                          child: SingleChildScrollView(child: child),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: _transportDock(),
    );
  }

  Widget _audioFailureBanner() {
    final message = _audioError;
    if (message == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Аудіорушій не готовий',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(
              message,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => unawaited(_runAudioDiagnostics()),
                icon: const Icon(Icons.bug_report_outlined),
                label: const Text('Зібрати звіт'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _generationPanel() => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ГЕНЕРАЦІЯ БЕКІНГУ',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: .8,
                ),
              ),
              SizedBox(height: 3),
              Text('Створи або онови музичну основу композиції.'),
            ],
          ),
          FilledButton.icon(
            onPressed: generating || !chordsConfirmed ? null : generate,
            icon: generating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: Text(
              generating
                  ? 'Створення…'
                  : arrangement == null
                  ? 'Створити бекінг'
                  : 'Оновити бекінг',
            ),
          ),
          if (arrangement != null)
            for (final part in const [
              (id: 'melody', label: 'Мелодія'),
              (id: 'bass', label: 'Бас'),
              (id: 'harmony', label: 'Гармонія'),
              (id: 'percussion', label: 'Ударні'),
            ])
              OutlinedButton.icon(
                onPressed:
                    generating || arrangementDirty || backingProject == null
                    ? null
                    : () => regeneratePart(part.id),
                icon: const Icon(Icons.refresh, size: 16),
                label: Text('Оновити ${part.label}'),
              ),
        ],
      ),
    ),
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
            Icon(
              Icons.graphic_eq,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'МУЗИЧНИЙ ПРОЄКТ',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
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
                arrangement == null
                    ? 'Не створено'
                    : arrangementDirty
                    ? 'Є зміни'
                    : 'Готовий',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _projectInfoRow('Жанр', switch (style) {
          BackingStyle.acoustic => 'Акустика',
          BackingStyle.rock => 'Рок',
          BackingStyle.ballad => 'Балада',
          BackingStyle.blues => 'Блюз',
        }),
        _projectInfoRow(
          'Тональність',
          '${roots[root]} ${minorMode ? 'мінор' : 'мажор'}',
        ),
        _projectInfoRow('Кількість акордів', '${projectChordTokens.length}'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 142,
              child: Text(
                'Які акорди',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            if (!chordsConfirmed)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Icon(
                  Icons.error_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            Expanded(
              child: Text(
                projectChordTokens.isEmpty
                    ? 'Не задано'
                    : projectChordTokens.join('  ·  '),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: chordsConfirmed
                      ? null
                      : Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
                softWrap: true,
              ),
            ),
          ],
        ),
        _projectInfoRow('BPM', '$bpm'),
        _projectInfoRow('Розмір', '$meter/$meterDenominator'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 142,
              child: Text(
                'Розбиття на сегменти',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final section in songSections)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            section.name,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(
              chordsConfirmed ? Icons.check_circle : Icons.error_outline,
              size: 16,
              color: chordsConfirmed
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 5),
            Text(
              chordsConfirmed
                  ? 'Гармонію підтверджено'
                  : chordsEverConfirmed
                  ? 'Гармонію не підтверджено'
                  : 'Гармонію не обрано',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: chordsConfirmed
                    ? null
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _projectInfoRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(
      children: [
        SizedBox(
          width: 142,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.labelMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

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
      frets: expanded ? 17 : 12,
      cellWidth: 48 * fretboardZoom,
      cellHeight: 45 * fretboardZoom,
      fitToWidth: true,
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
      onNoteTap: (midi) => unawaited(_auditionFretboardNote(midi)),
    );
  }

  Future<void> _auditionFretboardNote(int midi) async {
    if (!_fretboardSoundEnabled) return;
    try {
      await audio.auditionNote(midi);
    } catch (exception) {
      if (mounted)
        setState(() => _audioError = 'Не вдалося відтворити ноту: $exception');
    }
  }

  Future<void> openFretboardFullscreen() async {
    final landscapeLocked = await orientation.enterFretboardLandscape();
    try {
      await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) {
          void updateFretboard(VoidCallback update) {
            setState(update);
            refreshDialog(() {});
          }

          return Dialog.fullscreen(
            child: Scaffold(
              appBar: AppBar(
                title: const Text('Гриф'),
                actions: [
                  IconButton(
                    tooltip: 'Закрити гриф',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close),
                  ),
                  IconButton(
                    tooltip: 'Підсвічування гами',
                    onPressed: () => updateFretboard(() {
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
                    if (!landscapeLocked)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Цей браузер не дозволив зафіксувати альбомну орієнтацію. Увімкни автоповорот на пристрої та поверни його боком.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DropdownButton<int>(
                          key: const ValueKey('fretboard-fullscreen-root-selector'),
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
                              updateFretboard(() {
                                root = value;
                                automaticKey = false;
                              });
                            }
                          },
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: DropdownButton<MusicalScale>(
                            key: const ValueKey(
                              'fretboard-fullscreen-scale-selector',
                            ),
                            value: scale,
                            isExpanded: true,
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
                              if (value != null) {
                                updateFretboard(() => scale = value);
                              }
                            },
                          ),
                        ),
                        FilterChip(
                          label: const Text('Лише ноти гами'),
                          selected: showScaleOnly && !showChordShape,
                          onSelected: (value) => updateFretboard(() {
                            showScaleOnly = value;
                            if (value) showChordShape = false;
                          }),
                        ),
                        FilterChip(
                          label: const Text('Форма акорду'),
                          selected: showChordShape,
                          onSelected: (value) => updateFretboard(() {
                            showChordShape = value;
                            if (value) showScaleOnly = false;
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
          );
        },
      ),
      );
    } finally {
      await orientation.exitFretboardLandscape();
    }
  }

  Widget _harmonyModule() => HarmonyEditor(
    progression: progression,
    chordsConfirmed: chordsConfirmed,
    chordsEverConfirmed: chordsEverConfirmed,
    hasGeneratedHarmony: hasGeneratedHarmony,
    chordTokens: chordTokens,
    selectedChordIndex: selectedChordIndex,
    onChanged: (_) => _markChordsDirty(),
    onSelectChord: (index) => setState(() => selectedChordIndex = index),
    onDeleteChord: (index) {
      final tokens = chordTokens.toList()..removeAt(index);
      progression.text = tokens.join(' ');
      _markChordsDirty();
      setState(() {
        selectedChordIndex = tokens.isEmpty
            ? 0
            : selectedChordIndex.clamp(0, tokens.length - 1).toInt();
      });
    },
    onAddChord: () => chooseChord(),
    onMoveChord: (offset) => _moveChord(selectedChordIndex, offset),
    onEditChord: () => chooseChord(
      replaceIndex: selectedChordIndex.clamp(0, chordTokens.length - 1).toInt(),
    ),
    onConfirm: confirmChords,
    error: error,
    onGenerate: _generateRandomHarmony,
  );

  void _moveFretboardOverlay(
    Offset delta, {
    required double maxLeft,
    required double maxTop,
  }) {
    final current = _fretboardOffset.value;
    final currentLeft = current.dx.clamp(0.0, maxLeft).toDouble();
    final currentTop = current.dy.clamp(0.0, maxTop).toDouble();
    _fretboardOffset.value = Offset(
      (currentLeft + delta.dx).clamp(0.0, maxLeft).toDouble(),
      (currentTop + delta.dy).clamp(0.0, maxTop).toDouble(),
    );
  }

  Widget _fretboardModule({required double maxLeft, required double maxTop}) =>
      FretboardWorkspace(
        chordTokens: chordTokens,
        keyLabel: '${roots[root]} ${minorMode ? 'мінор' : 'мажор'}',
        root: root,
        onRootChanged: (value) => setState(() {
          root = value;
          automaticKey = false;
        }),
        scale: scale,
        onScaleChanged: (value) => setState(() => scale = value),
        showScaleOnly: showScaleOnly,
        onShowScaleOnlyChanged: (value) => setState(() {
          showScaleOnly = value;
          if (value) showChordShape = false;
        }),
        showChordShape: showChordShape,
        onShowChordShapeChanged: (value) => setState(() {
          showChordShape = value;
          if (value) showScaleOnly = false;
        }),
        selectedChordIndex: selectedChordIndex,
        fretboardZoom: fretboardZoom,
        canZoomOut: fretboardZoom > .8,
        canZoomIn: fretboardZoom < 1.6,
        soundEnabled: _fretboardSoundEnabled,
        onSoundChanged: (enabled) {
          setState(() => _fretboardSoundEnabled = enabled);
          unawaited(audio.setFretboardAudible(enabled));
        },
        onZoomOut: () => setState(
          () => fretboardZoom = (fretboardZoom - .1).clamp(.8, 1.6).toDouble(),
        ),
        onZoomIn: () => setState(
          () => fretboardZoom = (fretboardZoom + .1).clamp(.8, 1.6).toDouble(),
        ),
        onFullscreen: openFretboardFullscreen,
        onChordChanged: (value) => setState(() => selectedChordIndex = value),
        scrollController: workspaceFretboardScroll,
        fretboard: _workspaceFretboard(expanded: false),
        onDragUpdate: (delta) =>
            _moveFretboardOverlay(delta, maxLeft: maxLeft, maxTop: maxTop),
      );

  Widget _rhythmModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.speed),
      title: const Text('Ритм і характер'),
      subtitle: Text(
        '$bpm BPM · $meter/$meterDenominator · тривалість задається секціями',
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
                  songSections = _markPartStatesStale(
                    _rescaleSectionHarmony(),
                  );
                });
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
                  setState(() {
                    style = option;
                    scale = _scaleForGenre();
                    songSections = _markPartStatesStale(songSections);
                  });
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
          title: const Text('Автоматично застосовувати визначену тональність'),
          subtitle: const Text(
            'Це впливає на тоніку й лад генерації, не на показ підказки.',
          ),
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
                          scale = _scaleForGenre();
                          songSections = _markPartStatesStale(songSections);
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
                          songSections = _markPartStatesStale(songSections);
                        });
                        invalidateArrangement();
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Ймовірна тональність',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Switch.adaptive(
              value: showLikelyKey,
              onChanged: (value) => setState(() => showLikelyKey = value),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Opacity(
                opacity: showLikelyKey ? 1 : .38,
                child: Text(
                  keyCandidates.isEmpty
                      ? 'Не визначено'
                      : '${roots[keyCandidates.first.root]} ${keyCandidates.first.mode == MusicalMode.minor ? 'мінор' : 'мажор'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
          ],
        ),
        if (keyCandidates.length > 1 && chordsConfirmed && showLikelyKey)
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Інші варіанти: ${keyCandidates.skip(1).map((key) => '${roots[key.root]} ${key.mode == MusicalMode.minor ? 'мінор' : 'мажор'}').join(' · ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    ),
  );

  Future<void> _runAudioDiagnostics() async {
    Object? failure;
    try {
      await audio.runAudioDiagnostics();
    } catch (exception) {
      failure = exception;
    }
    if (!mounted) return;
    final report = audio.diagnosticReport;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          failure == null ? 'Діагностика аудіо' : 'Помилка діагностики',
        ),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: SelectableText(
              failure == null ? report : '$failure\n\n$report',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(
                  text: failure == null ? report : '$failure\n\n$report',
                ),
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Звіт скопійовано.')),
                );
              }
            },
            child: const Text('Копіювати звіт'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Закрити'),
          ),
        ],
      ),
    );
  }

  Widget _mixerModule() => MixerWorkspace(
    tracks: arrangement?.tracks ?? defaultTracks,
    masterVolume: _masterVolume,
    trackVolumes: trackVolumes,
    muted: muted,
    solo: solo,
    onMasterVolumeChanged: updateMasterVolume,
    onTrackVolumeChanged: updateTrackVolume,
    onTrackVolumeChangeEnd: commitTrackVolumeChange,
    onTrackMixChanged: updateTrackMix,
    onAudioDiagnostic: () => unawaited(_runAudioDiagnostics()),
    soundFontModule: _soundFontModule(),
  );

  Widget _soundFontModule() => ExpansionTile(
    leading: const Icon(Icons.piano),
    title: const Text('Тембри та інструменти'),
    subtitle: Text(soundFontFilename ?? audio.soundFontBank?.name ?? 'GeneralUser GS 2.0.3 · вбудований тембр'),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              soundFontFilename ?? (audio.soundFontBank == null
                  ? 'GeneralUser GS 2.0.3 завантажиться під час першого відтворення'
                  : audio.soundFontBank!.name),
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
          if (soundFontFilename != null)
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

  void _generateRandomHarmony() {
    if (playing) unawaited(stopPlayback());
    final nextSeed = ++_structureSeed;
    final key = KeyContext(
      root: root,
      scale: minorMode ? MusicalScale.naturalMinor : MusicalScale.major,
    );
    final generated = HarmonyProgressionGenerator.generateProcedural(
      key: key,
      seed: nextSeed,
      length: 4,
    );
    progression.text = generated.map((chord) => chord.label).join(' ');
    progression.selection = TextSelection.collapsed(
      offset: progression.text.length,
    );
    setState(() {
      chordsConfirmed = false;
      hasGeneratedHarmony = true;
      selectedChordIndex = 0;
      songSections = _markPartStatesStale(
        _refreshAutomaticSectionHarmony(),
      );
      error = null;
    });
    invalidateArrangement();
  }

  void _generateSongStructure() {
    final progressionChords = chordTokens
        .map(Chord.parse)
        .whereType<Chord>()
        .map((chord) => chord.label)
        .toList(growable: false);
    if (progressionChords.isEmpty) {
      setState(() => error = 'Спочатку додай хоча б один коректний акорд.');
      return;
    }
    final nextSeed = ++_structureSeed;
    final generated = SongStructureGenerator.generate(
      chords: progressionChords,
      seed: nextSeed,
      ticksPerBar: defaultTicksPerQuarter * 4 * meter ~/ meterDenominator,
    );
    unawaited(stopPlayback());
    setState(() {
      songSections = generated;
      backingProject = null;
      if (arrangement != null) arrangementDirty = true;
      error = null;
    });
  }

  Widget _songStructureOverview() => ValueListenableBuilder<bool>(
    valueListenable: _playingState,
    builder: (context, isPlaying, _) => SongStructureTimeline(
      sections: songSections,
      bpm: bpm,
      playheadPosition: _playheadPosition,
      playing: isPlaying,
      ticksPerBar: defaultTicksPerQuarter * 4 * meter ~/ meterDenominator,
      onAdd: _addSongSection,
      onGenerate: _generateSongStructure,
      onEdit: _editSongSection,
      onRemove: _removeSongSection,
      onMove: _moveSongSection,
    ),
  );

  Widget _arrangementOverview({String title = 'ПОВНА ЗВУКОВА ДОРІЖКА'}) =>
      ArrangementTimeline(
        title: title,
        arrangement: arrangement,
        sections: arrangement == null || backingProject != null
            ? songSections
            : const <SongSection>[],
        chordTokens: chordTokens,
        meter: meter,
        meterDenominator: meterDenominator,
        chordsConfirmed: chordsConfirmed,
        arrangementDirty: arrangementDirty,
        playheadPosition: _playheadPosition,
        onSeek: _seekToTick,
        defaultTracks: defaultTracks,
        trackColor: _trackColor,
      );

  Color _trackColor(ArrangementTrackKind kind) => switch (kind) {
    ArrangementTrackKind.percussion => LunaPalette.trackPercussion,
    ArrangementTrackKind.bass => LunaPalette.trackBass,
    ArrangementTrackKind.chords => LunaPalette.trackChords,
    ArrangementTrackKind.melody => LunaPalette.trackMelody,
    ArrangementTrackKind.other => LunaPalette.trackOther,
  };

  Widget _eventEditorModule() => ArrangementEventsPanel(
    arrangement: arrangement,
    onAdd: () => _editArrangementNote(),
    onEdit: (note) => _editArrangementNote(note),
    onDelete: _deleteArrangementNote,
    midiName: _midiName,
  );

  Widget _savedModule() => BackingLibraryPanel(
    loading: loadingSavedArrangements,
    savedArrangements: savedArrangements,
    currentArrangementId: arrangement?.id,
    canCopy: arrangement != null && !arrangementDirty,
    onRestore: _restoreArrangement,
    onDelete: _deleteSavedArrangement,
    onCopy: _copyArrangementSequence,
    onImport: _importArrangementSequence,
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
          if (songSections.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 1),
              child: Row(
                children: [
                  for (final section in songSections)
                    Expanded(
                      flex: section.segments
                          .fold<int>(
                            0,
                            (sum, segment) => sum + segment.durationBars,
                          )
                          .clamp(1, 128)
                          .toInt(),
                      child: Tooltip(
                        message: section.name,
                        child: Container(
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .62),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
            ),
            child: Slider(
              key: const ValueKey('transport-seek-slider'),
              value: canPlay ? progress : 0,
              min: 0,
              max: 1,
              onChanged: canPlay
                  ? (value) {
                      final target = _tickFromProgress(current, value);
                      _seeking = true;
                      resumeTick = target;
                      playheadTick = target;
                      _playheadPosition.value = target;
                    }
                  : null,
              onChangeEnd: canPlay
                  ? (value) => unawaited(
                      _seekToTick(_tickFromProgress(current, value)),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 1),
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
    final playButton = ValueListenableBuilder<bool>(
      valueListenable: _playingState,
      builder: (context, isPlaying, _) => IconButton.filled(
        tooltip: isPlaying ? 'Пауза' : 'Відтворити',
        onPressed: canPlay ? togglePlayback : null,
        icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
      ),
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
            onPressed: arrangement == null || arrangementDirty
                ? null
                : _saveCurrentArrangement,
            icon: const Icon(Icons.save_outlined),
          )
        : const SizedBox.shrink();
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
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Column(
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
                      const Divider(height: 12),
                      Row(children: [loopControl, const Spacer(), saveButton]),
                    ],
                  ),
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
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
