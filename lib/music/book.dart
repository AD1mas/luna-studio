import 'dart:convert';
import 'music.dart';

class Song {
  String title, body, memo;
  int shift, bpm, meterNumerator, meterDenominator;
  String rhythmType;
  List<String> rhythmPattern;
  Map<String, dynamic> sectionRhythms;
  Map<String, dynamic>? segments;

  Song(
    this.title,
    this.body,
    this.memo, {
    this.shift = 0,
    this.bpm = 84,
    this.meterNumerator = 4,
    this.meterDenominator = 4,
    this.rhythmType = 'strum',
    List<String>? rhythmPattern,
    Map<String, dynamic>? sectionRhythms,
    Map<String, dynamic>? segments,
  }) : rhythmPattern = rhythmPattern ?? [],
       sectionRhythms = sectionRhythms ?? {},
       segments = segments == null ? null : cloneSegments(segments) {
    if (this.segments != null) {
      if (!validSegmentsData(this.segments)) throw const FormatException();
      syncSegmentBody();
      if (body.length > 100000) throw const FormatException();
    }
  }

  bool get usesSegments => segments != null;

  Map<String, dynamic> get segmentDefinitions =>
      Map<String, dynamic>.from(segments?['definitions'] ?? const {});

  List<Map<String, dynamic>> get segmentOrder => [
    for (final item in (segments?['order'] as List? ?? const []))
      Map<String, dynamic>.from(item as Map),
  ];

  String get renderedBody => usesSegments ? renderSegmentBody(segments!) : body;

  void syncSegmentBody() {
    if (segments != null) body = renderSegmentBody(segments!);
  }

  void enableSegments() {
    if (segments != null) return;
    final lines = body.split('\n');
    final starts = <int>[0];
    for (var i = 1; i < lines.length; i++) {
      if (RegExp(r'^\s*#+\s*[^\[\]]+\s*$').hasMatch(lines[i])) {
        starts.add(i);
      }
    }
    final definitions = <String, dynamic>{};
    final order = <Map<String, dynamic>>[];
    final knownBodies = <String, String>{};
    for (var i = 0; i < starts.length; i++) {
      final start = starts[i];
      final end = i + 1 < starts.length ? starts[i + 1] : lines.length;
      final chunk = lines.sublist(start, end).join('\n').trimRight();
      if (chunk.trim().isEmpty) continue;
      final heading = RegExp(
        r'^\s*#+\s*(.+?)\s*
      final name = heading?[1]?.trim() ?? 'Частина ${definitions.length + 1}';
      final existing = knownBodies[chunk];
      if (existing != null) {
        order.add({'type': 'segment', 'id': existing});
        continue;
      }
      final id = 'segment_${definitions.length + 1}';
      definitions[id] = {'name': name, 'body': chunk};
      knownBodies[chunk] = id;
      order.add({'type': 'segment', 'id': id});
    }
    if (definitions.isEmpty) {
      definitions['segment_1'] = {'name': 'Основна частина', 'body': body};
      order.add({'type': 'segment', 'id': 'segment_1'});
    }
    segments = {'version': 1, 'definitions': definitions, 'order': order};
    syncSegmentBody();
  }

  List<Chord> get chords => token
      .allMatches(renderedBody)
      .map((m) => Chord.parse(m[1]!, shift))
      .whereType<Chord>()
      .toList();

  int get uniqueChordCount => chords.map((chord) => chord.label).toSet().length;

  List<String> get sectionNames => RegExp(
    r'^\s*#\s*([^\[\]]+)\s*$',
    multiLine: true,
  ).allMatches(renderedBody).map((match) => match[1]!.trim()).toSet().toList();

  Map<String, dynamic> toJson() => {
    'title': title,
    'body': renderedBody,
    'memo': memo,
    'shift': shift,
    'bpm': bpm,
    'meterNumerator': meterNumerator,
    'meterDenominator': meterDenominator,
    'rhythmType': rhythmType,
    'rhythmPattern': rhythmPattern,
    'sectionRhythms': sectionRhythms,
    if (segments != null) 'segments': cloneSegments(segments!),
  };
}

Map<String, dynamic> cloneSegments(Map source) =>
    jsonDecode(jsonEncode(source)) as Map<String, dynamic>;

String renderSegmentBody(Map<String, dynamic> data) {
  final definitions = Map<String, dynamic>.from(data['definitions'] as Map);
  final order = data['order'] as List;
  return [
    for (final raw in order)
      if (raw is Map && definitions[raw['id']] is Map)
        (definitions[raw['id']] as Map)['body'] as String,
  ].join('\n\n');
}

bool validSegmentsData(Object? raw) {
  if (raw is! Map) return false;
  if (raw.keys.toSet().difference({
        'version',
        'definitions',
        'order',
      }).isNotEmpty ||
      raw['version'] != 1 ||
      raw['definitions'] is! Map ||
      raw['order'] is! List) {
    return false;
  }
  final definitions = Map<String, dynamic>.from(raw['definitions'] as Map);
  final order = raw['order'] as List;
  if (definitions.isEmpty ||
      definitions.length > 100 ||
      order.isEmpty ||
      order.length > 500) {
    return false;
  }
  for (final entry in definitions.entries) {
    if (entry.key.isEmpty ||
        entry.key.length > 80 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(entry.key) ||
        entry.value is! Map) {
      return false;
    }
    final value = Map<String, dynamic>.from(entry.value as Map);
    if (value.keys.toSet().difference({'name', 'body'}).isNotEmpty ||
        value['name'] is! String ||
        (value['name'] as String).trim().isEmpty ||
        (value['name'] as String).length > 100 ||
        value['body'] is! String ||
        (value['body'] as String).length > 100000) {
      return false;
    }
  }
  final used = <String>{};
  for (final item in order) {
    if (item is! Map ||
        item.keys.toSet().difference({'type', 'id'}).isNotEmpty ||
        item['type'] != 'segment' ||
        item['id'] is! String ||
        !definitions.containsKey(item['id'])) {
      return false;
    }
    used.add(item['id'] as String);
  }
  if (used.length != definitions.length) return false;
  return true;
}

bool validRhythm(String type, List<String> pattern) {
  if (!const ['strum', 'picking'].contains(type) || pattern.length > 32) {
    return false;
  }
  final allowed = switch (type) {
    'strum' => const {'down', 'up', 'mute', 'rest'},
    'picking' => const {'1', '2', '3', '4', '5', '6'},
    _ => const <String>{},
  };
  return pattern.every(allowed.contains);
}

bool validSectionRhythms(Map<String, dynamic> sections) {
  if (sections.length > 100) return false;
  for (final value in sections.values) {
    if (value is! Map) return false;
    final type = value['type'];
    final rawPattern = value['pattern'];
    if (type is! String || rawPattern is! List) return false;
    if (!validRhythm(type, List<String>.from(rawPattern))) return false;
  }
  return true;
}

String pack(List<Song> songs) => jsonEncode({'version': 1, 'songs': songs});

List<Song> unpack(String raw) {
  final obj = jsonDecode(raw);
  if (obj['version'] != 1) throw const FormatException();
  final songs = [
    for (final s in obj['songs'] as List)
      Song(
        s['title'],
        s['body'],
        s['memo'],
        shift: s['shift'] ?? 0,
        bpm: s['bpm'] ?? 84,
        meterNumerator: s['meterNumerator'] ?? 4,
        meterDenominator: s['meterDenominator'] ?? 4,
        rhythmType: s['rhythmType'] ?? 'strum',
        rhythmPattern: List<String>.from(s['rhythmPattern'] ?? const []),
        sectionRhythms: Map<String, dynamic>.from(
          s['sectionRhythms'] ?? const {},
        ),
        segments: s['segments'] == null
            ? null
            : Map<String, dynamic>.from(s['segments'] as Map),
      ),
  ];
  if (songs.isEmpty ||
      songs.any(
        (s) =>
            s.title.trim().isEmpty ||
            s.bpm < 40 ||
            s.bpm > 200 ||
            s.shift.abs() > 12 ||
            s.meterNumerator < 2 ||
            s.meterNumerator > 12 ||
            !const [2, 4, 8, 16].contains(s.meterDenominator) ||
            !validRhythm(s.rhythmType, s.rhythmPattern) ||
            !validSectionRhythms(s.sectionRhythms) ||
            s.renderedBody.length > 100000 ||
            (s.segments != null && !validSegmentsData(s.segments)),
      )) {
    throw const FormatException();
  }
  return songs;
}

List<Song> examples() => [
  Song(
    'Місячна вправа',
    '# Куплет\n[Em]Тихо плине [C]ніч,\n[G]Срібний човен [D]на воді.',
    'Демо. Натисни акорд, щоб почути його.',
  ),
  Song('Вальс акордів', '# Вступ\n[Am] [Dm] [G] [C]', '', bpm: 96),
  Song('Перехід', '# Брідж\n[Dm] [G7] [Cmaj7] [Am]', '', bpm: 76),
];

/// A portable copy of just the selected score, without private notes.
String shareScore(Song song) => pack([
  Song(
    song.title,
    song.renderedBody,
    '',
    shift: song.shift,
    bpm: song.bpm,
    meterNumerator: song.meterNumerator,
    meterDenominator: song.meterDenominator,
    rhythmType: song.rhythmType,
    rhythmPattern: [...song.rhythmPattern],
    sectionRhythms: Map<String, dynamic>.from(song.sectionRhythms),
    segments: song.segments,
  ),
]);

List<Song> deviceSongs(String? raw) {
  if (raw == null) return [];
  final demos = examples().map(jsonEncode).toSet();
  return unpack(raw)..removeWhere((s) => demos.contains(jsonEncode(s)));
}

int addCopies(List<Song> local, List<Song> copies) {
  final seen = local.map(jsonEncode).toSet();
  final before = local.length;
  for (final song in copies) {
    if (seen.add(jsonEncode(song))) local.add(song);
  }
  return local.length - before;
}
,
        multiLine: true,
      ).firstMatch(chunk);
      final name = heading?[1]?.trim() ?? 'Частина ${definitions.length + 1}';
      final existing = knownBodies[chunk];
      if (existing != null) {
        order.add({'type': 'segment', 'id': existing});
        continue;
      }
      final id = 'segment_${definitions.length + 1}';
      definitions[id] = {'name': name, 'body': chunk};
      knownBodies[chunk] = id;
      order.add({'type': 'segment', 'id': id});
    }
    if (definitions.isEmpty) {
      definitions['segment_1'] = {'name': 'Основна частина', 'body': body};
      order.add({'type': 'segment', 'id': 'segment_1'});
    }
    segments = {'version': 1, 'definitions': definitions, 'order': order};
    syncSegmentBody();
  }

  List<Chord> get chords => token
      .allMatches(renderedBody)
      .map((m) => Chord.parse(m[1]!, shift))
      .whereType<Chord>()
      .toList();

  int get uniqueChordCount => chords.map((chord) => chord.label).toSet().length;

  List<String> get sectionNames => RegExp(
    r'^\s*#\s*([^\[\]]+)\s*$',
    multiLine: true,
  ).allMatches(renderedBody).map((match) => match[1]!.trim()).toSet().toList();

  Map<String, dynamic> toJson() => {
    'title': title,
    'body': renderedBody,
    'memo': memo,
    'shift': shift,
    'bpm': bpm,
    'meterNumerator': meterNumerator,
    'meterDenominator': meterDenominator,
    'rhythmType': rhythmType,
    'rhythmPattern': rhythmPattern,
    'sectionRhythms': sectionRhythms,
    if (segments != null) 'segments': cloneSegments(segments!),
  };
}

Map<String, dynamic> cloneSegments(Map source) =>
    jsonDecode(jsonEncode(source)) as Map<String, dynamic>;

String renderSegmentBody(Map<String, dynamic> data) {
  final definitions = Map<String, dynamic>.from(data['definitions'] as Map);
  final order = data['order'] as List;
  return [
    for (final raw in order)
      if (raw is Map && definitions[raw['id']] is Map)
        (definitions[raw['id']] as Map)['body'] as String,
  ].join('\n\n');
}

bool validSegmentsData(Object? raw) {
  if (raw is! Map) return false;
  if (raw.keys
          .toSet()
          .difference({'version', 'definitions', 'order'})
          .isNotEmpty ||
      raw['version'] != 1 ||
      raw['definitions'] is! Map ||
      raw['order'] is! List) {
    return false;
  }
  final definitions = Map<String, dynamic>.from(raw['definitions'] as Map);
  final order = raw['order'] as List;
  if (definitions.isEmpty ||
      definitions.length > 100 ||
      order.isEmpty ||
      order.length > 500) {
    return false;
  }
  for (final entry in definitions.entries) {
    if (entry.key.isEmpty ||
        entry.key.length > 80 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(entry.key) ||
        entry.value is! Map) {
      return false;
    }
    final value = Map<String, dynamic>.from(entry.value as Map);
    if (value.keys.toSet().difference({'name', 'body'}).isNotEmpty ||
        value['name'] is! String ||
        (value['name'] as String).trim().isEmpty ||
        (value['name'] as String).length > 100 ||
        value['body'] is! String ||
        (value['body'] as String).length > 100000) {
      return false;
    }
  }
  final used = <String>{};
  for (final item in order) {
    if (item is! Map ||
        item.keys.toSet().difference({'type', 'id'}).isNotEmpty ||
        item['type'] != 'segment' ||
        item['id'] is! String ||
        !definitions.containsKey(item['id'])) {
      return false;
    }
    used.add(item['id'] as String);
  }
  if (used.length != definitions.length) return false;
  return true;
}

bool validRhythm(String type, List<String> pattern) {
  if (!const ['strum', 'picking'].contains(type) || pattern.length > 32) {
    return false;
  }
  final allowed = switch (type) {
    'strum' => const {'down', 'up', 'mute', 'rest'},
    'picking' => const {'1', '2', '3', '4', '5', '6'},
    _ => const <String>{},
  };
  return pattern.every(allowed.contains);
}

bool validSectionRhythms(Map<String, dynamic> sections) {
  if (sections.length > 100) return false;
  for (final value in sections.values) {
    if (value is! Map) return false;
    final type = value['type'];
    final rawPattern = value['pattern'];
    if (type is! String || rawPattern is! List) return false;
    if (!validRhythm(type, List<String>.from(rawPattern))) return false;
  }
  return true;
}

String pack(List<Song> songs) => jsonEncode({'version': 1, 'songs': songs});

List<Song> unpack(String raw) {
  final obj = jsonDecode(raw);
  if (obj['version'] != 1) throw const FormatException();
  final songs = [
    for (final s in obj['songs'] as List)
      Song(
        s['title'],
        s['body'],
        s['memo'],
        shift: s['shift'] ?? 0,
        bpm: s['bpm'] ?? 84,
        meterNumerator: s['meterNumerator'] ?? 4,
        meterDenominator: s['meterDenominator'] ?? 4,
        rhythmType: s['rhythmType'] ?? 'strum',
        rhythmPattern: List<String>.from(s['rhythmPattern'] ?? const []),
        sectionRhythms: Map<String, dynamic>.from(
          s['sectionRhythms'] ?? const {},
        ),
        segments: s['segments'] == null
            ? null
            : Map<String, dynamic>.from(s['segments'] as Map),
      ),
  ];
  if (songs.isEmpty ||
      songs.any(
        (s) =>
            s.title.trim().isEmpty ||
            s.bpm < 40 ||
            s.bpm > 200 ||
            s.shift.abs() > 12 ||
            s.meterNumerator < 2 ||
            s.meterNumerator > 12 ||
            !const [2, 4, 8, 16].contains(s.meterDenominator) ||
            !validRhythm(s.rhythmType, s.rhythmPattern) ||
            !validSectionRhythms(s.sectionRhythms) ||
            s.renderedBody.length > 100000 ||
            (s.segments != null && !validSegmentsData(s.segments)),
      )) {
    throw const FormatException();
  }
  return songs;
}

List<Song> examples() => [
  Song(
    'Місячна вправа',
    '# Куплет\n[Em]Тихо плине [C]ніч,\n[G]Срібний човен [D]на воді.',
    'Демо. Натисни акорд, щоб почути його.',
  ),
  Song('Вальс акордів', '# Вступ\n[Am] [Dm] [G] [C]', '', bpm: 96),
  Song('Перехід', '# Брідж\n[Dm] [G7] [Cmaj7] [Am]', '', bpm: 76),
];

/// A portable copy of just the selected score, without private notes.
String shareScore(Song song) => pack([
  Song(
    song.title,
    song.renderedBody,
    '',
    shift: song.shift,
    bpm: song.bpm,
    meterNumerator: song.meterNumerator,
    meterDenominator: song.meterDenominator,
    rhythmType: song.rhythmType,
    rhythmPattern: [...song.rhythmPattern],
    sectionRhythms: Map<String, dynamic>.from(song.sectionRhythms),
    segments: song.segments,
  ),
]);

List<Song> deviceSongs(String? raw) {
  if (raw == null) return [];
  final demos = examples().map(jsonEncode).toSet();
  return unpack(raw)..removeWhere((s) => demos.contains(jsonEncode(s)));
}

int addCopies(List<Song> local, List<Song> copies) {
  final seen = local.map(jsonEncode).toSet();
  final before = local.length;
  for (final song in copies) {
    if (seen.add(jsonEncode(song))) local.add(song);
  }
  return local.length - before;
}
