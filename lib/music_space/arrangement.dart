import 'dart:convert';

import '../music/music.dart';
export '../music/music.dart' show MusicalMode;

/// Editable, song-linked arrangement data.
///
/// Musical time is stored as integer ticks (960 ticks per quarter note by
/// default), never as pixels or floating-point seconds. This keeps note
/// positions stable when tempo, zoom, or meter changes.
const int defaultTicksPerQuarter = 960;

enum ArrangementTrackKind { percussion, bass, chords, melody, other }

class ArrangementNote {
  final String id;
  final String trackId;
  final int startTick;
  final int durationTicks;
  final int midi;
  final double velocity;

  const ArrangementNote({
    required this.id,
    required this.trackId,
    required this.startTick,
    required this.durationTicks,
    required this.midi,
    this.velocity = 0.8,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'trackId': trackId,
    'startTick': startTick,
    'durationTicks': durationTicks,
    'midi': midi,
    'velocity': velocity,
  };

  factory ArrangementNote.fromJson(Map<String, dynamic> json) =>
      ArrangementNote(
        id: json['id'] as String,
        trackId: json['trackId'] as String,
        startTick: json['startTick'] as int,
        durationTicks: json['durationTicks'] as int,
        midi: json['midi'] as int,
        velocity: (json['velocity'] as num?)?.toDouble() ?? 0.8,
      );
}

class ArrangementTrack {
  final String id;
  final String name;
  final ArrangementTrackKind kind;
  final bool muted;
  final bool solo;
  final double volume;

  const ArrangementTrack({
    required this.id,
    required this.name,
    required this.kind,
    this.muted = false,
    this.solo = false,
    this.volume = 1,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'muted': muted,
    'solo': solo,
    'volume': volume,
  };

  factory ArrangementTrack.fromJson(Map<String, dynamic> json) =>
      ArrangementTrack(
        id: json['id'] as String,
        name: json['name'] as String,
        kind: ArrangementTrackKind.values.byName(json['kind'] as String),
        muted: json['muted'] as bool? ?? false,
        solo: json['solo'] as bool? ?? false,
        volume: (json['volume'] as num?)?.toDouble() ?? 1,
      );
}

/// One editable arrangement belongs to a song by [songId], but is stored
/// independently from the song's lyrics, chords, and reusable sections.
class MusicArrangement {
  final String id;
  final String songId;
  final String name;
  final int bpm;
  final int meterNumerator;
  final int meterDenominator;
  final int ticksPerQuarter;
  final int loopStartTick;
  final int loopEndTick;
  final int? keyRoot;
  final MusicalMode? keyMode;
  final List<String> sourceChords;
  final String? generatorStyle;
  final int barsPerChord;
  final List<ArrangementTrack> tracks;
  final List<ArrangementNote> notes;

  const MusicArrangement({
    required this.id,
    required this.songId,
    required this.name,
    this.bpm = 120,
    this.meterNumerator = 4,
    this.meterDenominator = 4,
    this.ticksPerQuarter = defaultTicksPerQuarter,
    this.loopStartTick = 0,
    this.loopEndTick = 7680,
    this.keyRoot,
    this.keyMode,
    this.sourceChords = const [],
    this.generatorStyle,
    this.barsPerChord = 1,
    this.tracks = const [],
    this.notes = const [],
  });

  int get ticksPerBar =>
      ticksPerQuarter * 4 * meterNumerator ~/ meterDenominator;

  bool get hasSoloTracks => tracks.any((track) => track.solo);

  /// Applies standard mixer rules: mute always wins; when any track is soloed,
  /// only soloed, unmuted tracks are audible.
  bool isTrackAudible(String trackId) {
    final matches = tracks.where((track) => track.id == trackId);
    if (matches.isEmpty) return false;
    final track = matches.first;
    return !track.muted && (!hasSoloTracks || track.solo);
  }

  double get durationSeconds =>
      (loopEndTick - loopStartTick) * 60 / (ticksPerQuarter * bpm);

  int ticksForSubdivision(int subdivisionsPerQuarter) {
    if (subdivisionsPerQuarter < 1 ||
        ticksPerQuarter % subdivisionsPerQuarter != 0) {
      throw ArgumentError.value(
        subdivisionsPerQuarter,
        'subdivisionsPerQuarter',
      );
    }
    return ticksPerQuarter ~/ subdivisionsPerQuarter;
  }

  int quantizeTick(int tick, {required int subdivisionsPerQuarter}) {
    final step = ticksForSubdivision(subdivisionsPerQuarter);
    return ((tick / step).round() * step).clamp(0, loopEndTick).toInt();
  }

  MusicArrangement copyWith({
    String? name,
    int? bpm,
    int? meterNumerator,
    int? meterDenominator,
    int? loopStartTick,
    int? loopEndTick,
    int? keyRoot,
    MusicalMode? keyMode,
    List<String>? sourceChords,
    String? generatorStyle,
    int? barsPerChord,
    List<ArrangementTrack>? tracks,
    List<ArrangementNote>? notes,
  }) => MusicArrangement(
    id: id,
    songId: songId,
    name: name ?? this.name,
    bpm: bpm ?? this.bpm,
    meterNumerator: meterNumerator ?? this.meterNumerator,
    meterDenominator: meterDenominator ?? this.meterDenominator,
    ticksPerQuarter: ticksPerQuarter,
    loopStartTick: loopStartTick ?? this.loopStartTick,
    loopEndTick: loopEndTick ?? this.loopEndTick,
    keyRoot: keyRoot ?? this.keyRoot,
    keyMode: keyMode ?? this.keyMode,
    sourceChords: sourceChords ?? this.sourceChords,
    generatorStyle: generatorStyle ?? this.generatorStyle,
    barsPerChord: barsPerChord ?? this.barsPerChord,
    tracks: tracks ?? this.tracks,
    notes: notes ?? this.notes,
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'id': id,
    'songId': songId,
    'name': name,
    'bpm': bpm,
    'meterNumerator': meterNumerator,
    'meterDenominator': meterDenominator,
    'ticksPerQuarter': ticksPerQuarter,
    'loopStartTick': loopStartTick,
    'loopEndTick': loopEndTick,
    if (keyRoot != null) 'keyRoot': keyRoot,
    if (keyMode != null) 'keyMode': keyMode!.name,
    'sourceChords': sourceChords,
    if (generatorStyle != null) 'generatorStyle': generatorStyle,
    'barsPerChord': barsPerChord,
    'tracks': tracks.map((track) => track.toJson()).toList(),
    'notes': notes.map((note) => note.toJson()).toList(),
  };

  factory MusicArrangement.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) {
      throw const FormatException('Непідтримувана версія аранжування.');
    }
    final arrangement = MusicArrangement(
      id: json['id'] as String,
      songId: json['songId'] as String,
      name: json['name'] as String,
      bpm: json['bpm'] as int? ?? 92,
      meterNumerator: json['meterNumerator'] as int? ?? 4,
      meterDenominator: json['meterDenominator'] as int? ?? 4,
      ticksPerQuarter:
          json['ticksPerQuarter'] as int? ?? defaultTicksPerQuarter,
      loopStartTick: json['loopStartTick'] as int? ?? 0,
      loopEndTick: json['loopEndTick'] as int? ?? 7680,
      keyRoot: json['keyRoot'] as int?,
      keyMode: json['keyMode'] == null
          ? null
          : MusicalMode.values.byName(json['keyMode'] as String),
      sourceChords: [
        for (final chord in json['sourceChords'] as List? ?? const [])
          chord as String,
      ],
      generatorStyle: json['generatorStyle'] as String?,
      barsPerChord: json['barsPerChord'] as int? ?? 1,
      tracks: [
        for (final item in json['tracks'] as List? ?? const [])
          ArrangementTrack.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
      notes: [
        for (final item in json['notes'] as List? ?? const [])
          ArrangementNote.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
    );
    if (!arrangement.isValid) {
      throw const FormatException('Некоректні дані аранжування.');
    }
    return arrangement;
  }

  bool get isValid {
    if (id.isEmpty ||
        songId.isEmpty ||
        name.trim().isEmpty ||
        bpm < 30 ||
        bpm > 300 ||
        meterNumerator < 1 ||
        meterNumerator > 32 ||
        !const [2, 4, 8, 16].contains(meterDenominator) ||
        ticksPerQuarter < 24 ||
        ticksPerQuarter > 15360 ||
        ticksPerQuarter % 24 != 0 ||
        loopStartTick < 0 ||
        loopEndTick <= loopStartTick ||
        loopEndTick > ticksPerBar * 1024 ||
        (keyRoot != null && (keyRoot! < 0 || keyRoot! > 11)) ||
        tracks.length > 32 ||
        sourceChords.length > 1024 ||
        sourceChords.any((chord) => chord.trim().isEmpty) ||
        barsPerChord < 1 ||
        barsPerChord > 64 ||
        notes.length > 100000) {
      return false;
    }
    final trackIds = tracks.map((track) => track.id).toSet();
    if (trackIds.length != tracks.length ||
        tracks.any(
          (track) =>
              track.id.isEmpty ||
              track.name.trim().isEmpty ||
              !track.volume.isFinite ||
              track.volume < 0 ||
              track.volume > 1,
        )) {
      return false;
    }
    return notes.every(
      (note) =>
          note.id.isNotEmpty &&
          trackIds.contains(note.trackId) &&
          note.startTick >= loopStartTick &&
          note.durationTicks > 0 &&
          note.startTick + note.durationTicks <= loopEndTick &&
          note.midi >= 0 &&
          note.midi <= 127 &&
          note.velocity.isFinite &&
          note.velocity >= 0 &&
          note.velocity <= 1,
    );
  }
}

/// Portable event-sequence format. This stores musical instructions, not audio.
class ArrangementSequenceCodec {
  static const format = 'luma.music-arrangement';
  static const currentVersion = 1;

  static String encode(MusicArrangement arrangement) {
    if (!arrangement.isValid) {
      throw ArgumentError('Некоректне аранжування.');
    }
    return const JsonEncoder.withIndent('  ').convert({
      'format': format,
      'version': currentVersion,
      'arrangement': arrangement.toJson(),
    });
  }

  static MusicArrangement decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != format ||
        decoded['version'] != currentVersion ||
        decoded['arrangement'] is! Map) {
      throw const FormatException('Невідомий формат послідовності Luma.');
    }
    return MusicArrangement.fromJson(
      Map<String, dynamic>.from(decoded['arrangement'] as Map),
    );
  }
}

class KeyCandidate {
  final int root;
  final MusicalMode mode;
  final double score;

  const KeyCandidate(this.root, this.mode, this.score);
}

/// Estimates a key from pitch-class weights. It deliberately returns ranked
/// candidates rather than pretending enharmonic/relative keys are certain.
class MusicalKeyDetector {
  static const majorProfile = [
    6.35,
    2.23,
    3.48,
    2.33,
    4.38,
    4.09,
    2.52,
    5.19,
    2.39,
    3.66,
    2.29,
    2.88,
  ];
  static const minorProfile = [
    6.33,
    2.68,
    3.52,
    5.38,
    2.60,
    3.53,
    2.54,
    4.75,
    3.98,
    2.69,
    3.34,
    3.17,
  ];

  static List<KeyCandidate> detect(List<int> midiNotes) {
    if (midiNotes.isEmpty) return const [];
    final weights = List<double>.filled(12, 0);
    for (final midi in midiNotes) {
      if (midi >= 0 && midi <= 127) weights[midi % 12]++;
    }
    return _rank(weights);
  }

  /// Estimates tonal centers from a chord progression. Roots carry the
  /// strongest weight; thirds and fifths provide harmonic context.
  static List<KeyCandidate> detectChords(List<Chord> chords) {
    if (chords.isEmpty) return const [];
    final weights = List<double>.filled(12, 0);
    for (final chord in chords) {
      weights[chord.root] += 2.5;
      final tones = chord.tones;
      if (tones.length > 1) weights[tones[1]] += 1.4;
      if (tones.length > 2) weights[tones[2]] += 0.9;
      for (var i = 3; i < tones.length; i++) {
        weights[tones[i]] += 0.35;
      }
    }
    return _rank(weights);
  }

  static List<KeyCandidate> _rank(List<double> weights) {
    final total = weights.reduce((a, b) => a + b);
    if (total == 0) return const [];
    final mean = total / 12;
    final centered = weights.map((value) => value - mean).toList();
    final candidates = <KeyCandidate>[];
    for (var root = 0; root < 12; root++) {
      for (final mode in MusicalMode.values) {
        final profile = mode == MusicalMode.major ? majorProfile : minorProfile;
        var score = 0.0;
        for (var i = 0; i < 12; i++) {
          score += centered[(i + root) % 12] * profile[i];
        }
        candidates.add(KeyCandidate(root, mode, score));
      }
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates.take(3).toList(growable: false);
  }
}
