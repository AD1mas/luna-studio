import 'dart:convert';
import 'music.dart';

class Song {
  String title, body, memo;
  int shift, bpm;
  Song(this.title, this.body, this.memo, {this.shift = 0, this.bpm = 84});
  List<Chord> get chords => token
      .allMatches(body)
      .map((m) => Chord.parse(m[1]!, shift))
      .whereType<Chord>()
      .toList();
  Map<String, dynamic> toJson() => {
    'title': title,
    'body': body,
    'memo': memo,
    'shift': shift,
    'bpm': bpm,
  };
}

String pack(List<Song> songs) => jsonEncode({'version': 1, 'songs': songs});
List<Song> unpack(String raw) {
  final obj = jsonDecode(raw);
  if (obj['version'] != 1) throw const FormatException();
  final songs = [
    for (final s in obj['songs'] as List)
      Song(s['title'], s['body'], s['memo'], shift: s['shift'], bpm: s['bpm']),
  ];
  if (songs.isEmpty ||
      songs.any(
        (s) =>
            s.title.trim().isEmpty ||
            s.bpm < 40 ||
            s.bpm > 200 ||
            s.shift.abs() > 12,
      ))
    throw const FormatException();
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
String shareScore(Song song) =>
    pack([Song(song.title, song.body, '', shift: song.shift, bpm: song.bpm)]);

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
