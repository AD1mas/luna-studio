import 'dart:convert';
import 'dart:math' as math;
import '../music/music.dart';
import 'arrangement.dart';

enum SongSectionRole {
  intro,
  verse,
  preChorus,
  chorus,
  postChorus,
  transition,
  bridge,
  instrumental,
  breakdown,
  finalChorus,
  outro,
  custom,
}

enum HarmonyOrigin { automatic, manual, edited, imported }

enum MelodicMotion { balanced, ascending, descending, arch, sparse, leaping }

class KeyContext {
  final int root;
  final MusicalScale scale;
  final MusicalMode? modeOverride;
  const KeyContext({
    required this.root,
    this.scale = MusicalScale.major,
    this.modeOverride,
  });
  bool get isValid => root >= 0 && root < 12;
  MusicalMode get mode =>
      modeOverride ??
      (const {
            MusicalScale.major,
            MusicalScale.majorPentatonic,
            MusicalScale.lydian,
            MusicalScale.mixolydian,
          }.contains(scale)
          ? MusicalMode.major
          : MusicalMode.minor);
  List<int> get pitchClasses => ScaleDefinition.pitchClasses(root, scale);
  Map<String, dynamic> toJson() => {
    'root': root,
    'scale': scale.name,
    if (modeOverride != null) 'mode': modeOverride!.name,
  };
  factory KeyContext.fromJson(Map<String, dynamic> json) => KeyContext(
    root: json['root'] as int,
    scale: MusicalScale.values.byName(
      json['scale'] as String? ?? MusicalScale.major.name,
    ),
    modeOverride: json['mode'] == null
        ? null
        : MusicalMode.values.byName(json['mode'] as String),
  );
}

class SectionGenerationProfile {
  final double? energy, density, tension;
  final int? registerShift;
  final MelodicMotion? melodicMotion;
  const SectionGenerationProfile({
    this.energy,
    this.density,
    this.tension,
    this.registerShift,
    this.melodicMotion,
  });
  bool get isValid =>
      (energy == null || (energy!.isFinite && energy! >= 0 && energy! <= 1)) &&
      (density == null ||
          (density!.isFinite && density! >= 0 && density! <= 1)) &&
      (tension == null ||
          (tension!.isFinite && tension! >= 0 && tension! <= 1)) &&
      (registerShift == null ||
          (registerShift! >= -24 && registerShift! <= 24));
  Map<String, dynamic> toJson() => {
    if (energy != null) 'energy': energy,
    if (density != null) 'density': density,
    if (tension != null) 'tension': tension,
    if (registerShift != null) 'registerShift': registerShift,
    if (melodicMotion != null) 'melodicMotion': melodicMotion!.name,
  };
  factory SectionGenerationProfile.fromJson(Map<String, dynamic> json) =>
      SectionGenerationProfile(
        energy: (json['energy'] as num?)?.toDouble(),
        density: (json['density'] as num?)?.toDouble(),
        tension: (json['tension'] as num?)?.toDouble(),
        registerShift: json['registerShift'] as int?,
        melodicMotion: json['melodicMotion'] == null
            ? null
            : MelodicMotion.values.byName(json['melodicMotion'] as String),
      );
}

class HarmonyEvent {
  final String id, chord;
  final int startTick, durationTicks;
  final HarmonyOrigin origin;
  const HarmonyEvent({
    required this.id,
    required this.chord,
    required this.startTick,
    required this.durationTicks,
    this.origin = HarmonyOrigin.manual,
  });
  bool get isValid =>
      id.isNotEmpty &&
      Chord.parse(chord) != null &&
      startTick >= 0 &&
      durationTicks > 0;
  Map<String, dynamic> toJson() => {
    'id': id,
    'chord': chord,
    'startTick': startTick,
    'durationTicks': durationTicks,
    'origin': origin.name,
  };
  factory HarmonyEvent.fromJson(Map<String, dynamic> json) => HarmonyEvent(
    id: json['id'] as String,
    chord: json['chord'] as String,
    startTick: json['startTick'] as int,
    durationTicks: json['durationTicks'] as int,
    origin: HarmonyOrigin.values.byName(
      json['origin'] as String? ?? HarmonyOrigin.manual.name,
    ),
  );
}

class PartGenerationState {
  final String trackId, generatorVersion;
  final int seed;
  final bool locked, stale;
  final String? sourceFingerprint;
  const PartGenerationState({
    required this.trackId,
    required this.seed,
    required this.generatorVersion,
    this.locked = false,
    this.stale = false,
    this.sourceFingerprint,
  });
  bool get isValid =>
      trackId.isNotEmpty &&
      generatorVersion.isNotEmpty &&
      (sourceFingerprint == null || sourceFingerprint!.length <= 256);
  Map<String, dynamic> toJson() => {
    'trackId': trackId,
    'seed': seed,
    'generatorVersion': generatorVersion,
    'locked': locked,
    'stale': stale,
    if (sourceFingerprint != null) 'sourceFingerprint': sourceFingerprint,
  };
  factory PartGenerationState.fromJson(Map<String, dynamic> json) =>
      PartGenerationState(
        trackId: json['trackId'] as String,
        seed: json['seed'] as int? ?? 0,
        generatorVersion: json['generatorVersion'] as String? ?? 'legacy',
        locked: json['locked'] as bool? ?? false,
        stale: json['stale'] as bool? ?? false,
        sourceFingerprint: json['sourceFingerprint'] as String?,
      );
}

class MusicalSegment {
  final String id, name;
  final int durationBars;
  final List<HarmonyEvent> harmony;
  final List<PartGenerationState> partStates;
  const MusicalSegment({
    required this.id,
    required this.name,
    required this.durationBars,
    this.harmony = const [],
    this.partStates = const [],
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'durationBars': durationBars,
    'harmony': harmony.map((event) => event.toJson()).toList(),
    'partStates': partStates.map((state) => state.toJson()).toList(),
  };
  factory MusicalSegment.fromJson(Map<String, dynamic> json) => MusicalSegment(
    id: json['id'] as String,
    name: json['name'] as String,
    durationBars: json['durationBars'] as int,
    harmony: [
      for (final item in json['harmony'] as List? ?? const [])
        HarmonyEvent.fromJson(Map<String, dynamic>.from(item as Map)),
    ],
    partStates: [
      for (final item in json['partStates'] as List? ?? const [])
        PartGenerationState.fromJson(Map<String, dynamic>.from(item as Map)),
    ],
  );
  bool isValid({required int ticksPerBar, required Set<String> trackIds}) {
    if (ticksPerBar <= 0 ||
        durationBars < 1 ||
        durationBars > 128 ||
        durationBars > (1 << 30) ~/ ticksPerBar)
      return false;
    final segmentTicks = durationBars * ticksPerBar;
    final harmonyIds = harmony.map((event) => event.id).toSet();
    final stateIds = partStates.map((state) => state.trackId).toSet();
    return id.isNotEmpty &&
        name.trim().isNotEmpty &&
        durationBars >= 1 &&
        durationBars <= 1024 &&
        harmony.length <= 4096 &&
        harmonyIds.length == harmony.length &&
        harmony.every(
          (event) =>
              event.isValid &&
              event.startTick <= segmentTicks &&
              event.durationTicks <= segmentTicks - event.startTick,
        ) &&
        stateIds.length == partStates.length &&
        partStates.every(
          (state) => state.isValid && trackIds.contains(state.trackId),
        );
  }
}

class SongSection {
  final String id, name;
  final SongSectionRole role;
  final List<MusicalSegment> segments;
  final SectionGenerationProfile profile;
  const SongSection({
    required this.id,
    required this.name,
    required this.role,
    required this.segments,
    this.profile = const SectionGenerationProfile(),
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'role': role.name,
    'segments': segments.map((segment) => segment.toJson()).toList(),
    'profile': profile.toJson(),
  };
  factory SongSection.fromJson(Map<String, dynamic> json) => SongSection(
    id: json['id'] as String,
    name: json['name'] as String,
    role: SongSectionRole.values.byName(json['role'] as String),
    segments: [
      for (final item in json['segments'] as List? ?? const [])
        MusicalSegment.fromJson(Map<String, dynamic>.from(item as Map)),
    ],
    profile: json['profile'] is Map
        ? SectionGenerationProfile.fromJson(
            Map<String, dynamic>.from(json['profile'] as Map),
          )
        : const SectionGenerationProfile(),
  );
}

class SegmentPlacement {
  final String sectionId, sectionName;
  final SongSectionRole role;
  final MusicalSegment segment;
  final int startTick, endTick;
  const SegmentPlacement({
    required this.sectionId,
    required this.sectionName,
    required this.role,
    required this.segment,
    required this.startTick,
    required this.endTick,
  });
}

class BackingProject {
  static const currentSchemaVersion = 1;
  final String id, name, generatorVersion;
  final String? genrePresetId;
  final int seed;
  final KeyContext? keyContext;
  final MusicArrangement arrangement;
  final List<SongSection> sections;
  const BackingProject({
    required this.id,
    required this.name,
    required this.arrangement,
    required this.sections,
    this.genrePresetId,
    this.seed = 0,
    this.generatorVersion = '1',
    this.keyContext,
  });

  int get totalBars => sections.fold(
    0,
    (sum, section) =>
        sum +
        section.segments.fold(
          0,
          (segmentSum, segment) => segmentSum + segment.durationBars,
        ),
  );

  List<SegmentPlacement> get segmentPlacements {
    var tick = arrangement.loopStartTick;
    final result = <SegmentPlacement>[];
    for (final section in sections) {
      for (final segment in section.segments) {
        final end = tick + segment.durationBars * arrangement.ticksPerBar;
        result.add(
          SegmentPlacement(
            sectionId: section.id,
            sectionName: section.name,
            role: section.role,
            segment: segment,
            startTick: tick,
            endTick: end,
          ),
        );
        tick = end;
      }
    }
    return result;
  }

  bool get isValid {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        generatorVersion.isEmpty ||
        sections.isEmpty ||
        sections.length > 128 ||
        !arrangement.isValid ||
        (genrePresetId != null && genrePresetId!.trim().isEmpty) ||
        (keyContext != null && !keyContext!.isValid) ||
        (keyContext != null &&
            arrangement.keyRoot != null &&
            keyContext!.root != arrangement.keyRoot) ||
        (keyContext != null &&
            arrangement.keyMode != null &&
            keyContext!.mode != arrangement.keyMode))
      return false;
    final sectionIds = sections.map((section) => section.id).toSet();
    final segments = sections.expand((section) => section.segments).toList();
    final segmentIds = segments.map((segment) => segment.id).toSet();
    if (sectionIds.length != sections.length ||
        segments.isEmpty ||
        segments.length > 1024 ||
        segmentIds.length != segments.length ||
        sections.any(
          (section) =>
              section.id.isEmpty ||
              section.name.trim().isEmpty ||
              section.segments.isEmpty ||
              !section.profile.isValid,
        ))
      return false;
    final trackIds = arrangement.tracks.map((track) => track.id).toSet();
    if (segments.any(
      (segment) => !segment.isValid(
        ticksPerBar: arrangement.ticksPerBar,
        trackIds: trackIds,
      ),
    ))
      return false;
    if (totalBars < 1 ||
        totalBars > 1024 ||
        totalBars > (1 << 30) ~/ arrangement.ticksPerBar)
      return false;
    return totalBars * arrangement.ticksPerBar ==
        arrangement.loopEndTick - arrangement.loopStartTick;
  }

  Map<String, dynamic> toJson() => {
    'version': currentSchemaVersion,
    'id': id,
    'name': name,
    if (genrePresetId != null) 'genrePresetId': genrePresetId,
    'seed': seed,
    'generatorVersion': generatorVersion,
    if (keyContext != null) 'keyContext': keyContext!.toJson(),
    'arrangement': arrangement.toJson(),
    'sections': sections.map((section) => section.toJson()).toList(),
  };

  factory BackingProject.fromJson(Map<String, dynamic> json) {
    if (json['version'] != currentSchemaVersion)
      throw const FormatException('Непідтримувана версія музичного проєкту.');
    final project = BackingProject(
      id: json['id'] as String,
      name: json['name'] as String,
      genrePresetId: json['genrePresetId'] as String?,
      seed: json['seed'] as int? ?? 0,
      generatorVersion: json['generatorVersion'] as String? ?? '1',
      keyContext: json['keyContext'] is Map
          ? KeyContext.fromJson(
              Map<String, dynamic>.from(json['keyContext'] as Map),
            )
          : null,
      arrangement: MusicArrangement.fromJson(
        Map<String, dynamic>.from(json['arrangement'] as Map),
      ),
      sections: [
        for (final item in json['sections'] as List? ?? const [])
          SongSection.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
    );
    if (!project.isValid)
      throw const FormatException('Некоректна структура музичного проєкту.');
    return project;
  }

  /// Wraps a legacy one-loop arrangement without changing its existing events.
  factory BackingProject.fromLegacyArrangement(MusicArrangement legacy) {
    if (!legacy.isValid ||
        (legacy.loopEndTick - legacy.loopStartTick) % legacy.ticksPerBar != 0) {
      throw const FormatException('Неможливо мігрувати старий бекінг.');
    }
    final totalBars =
        (legacy.loopEndTick - legacy.loopStartTick) ~/ legacy.ticksPerBar;
    final harmony = <HarmonyEvent>[];
    for (var index = 0; index < legacy.sourceChords.length; index++) {
      final chord = Chord.parse(legacy.sourceChords[index]);
      if (chord == null) continue;
      final start = index * legacy.barsPerChord * legacy.ticksPerBar;
      if (start >= totalBars * legacy.ticksPerBar) break;
      harmony.add(
        HarmonyEvent(
          id: 'legacy_harmony_$index',
          chord: chord.label,
          startTick: start,
          durationTicks: math
              .min(
                legacy.barsPerChord * legacy.ticksPerBar,
                totalBars * legacy.ticksPerBar - start,
              )
              .toInt(),
          origin: HarmonyOrigin.imported,
        ),
      );
    }
    final key = legacy.keyRoot == null || legacy.keyMode == null
        ? null
        : KeyContext(
            root: legacy.keyRoot!,
            scale: legacy.keyMode == MusicalMode.major
                ? MusicalScale.major
                : MusicalScale.naturalMinor,
          );
    return BackingProject(
      id: legacy.id,
      name: legacy.name,
      genrePresetId: legacy.generatorStyle,
      seed: 0,
      generatorVersion: 'legacy',
      keyContext: key,
      arrangement: legacy,
      sections: [
        SongSection(
          id: 'legacy_section',
          name: 'Імпортований фрагмент',
          role: SongSectionRole.custom,
          segments: [
            MusicalSegment(
              id: 'legacy_segment',
              name: legacy.name,
              durationBars: totalBars,
              harmony: harmony,
            ),
          ],
        ),
      ],
    );
  }
}

class BackingProjectCodec {
  static const format = 'luma.backing-project';
  static const currentVersion = BackingProject.currentSchemaVersion;
  static String encode(BackingProject project) {
    if (!project.isValid) throw ArgumentError('Некоректний музичний проєкт.');
    return const JsonEncoder.withIndent('  ').convert({
      'format': format,
      'version': currentVersion,
      'project': project.toJson(),
    });
  }

  static BackingProject decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != format ||
        decoded['version'] != currentVersion ||
        decoded['project'] is! Map) {
      throw const FormatException('Невідомий формат проєкту Luma.');
    }
    return BackingProject.fromJson(
      Map<String, dynamic>.from(decoded['project'] as Map),
    );
  }
}
