import 'music.dart';

final section = RegExp(r'^\s*#+\s*([^\[\]]+)\s*$');
final capoLine = RegExp(
  r'^[ \t]*\{capo:[ \t]*(\d{1,2})\}[ \t]*$',
  multiLine: true,
  caseSensitive: false,
);
int capoOf(String text) =>
    int.tryParse(capoLine.firstMatch(text)?[1] ?? '')?.clamp(0, 12) ?? 0;
String withCapo(String text, int capo) {
  final rest = text.replaceAll(
    RegExp(
      r'^[ \t]*\{capo:[ \t]*\d{1,2}\}[ \t]*\n?',
      multiLine: true,
      caseSensitive: false,
    ),
    '',
  );
  return capo == 0 ? rest : '{capo: $capo}\n$rest';
}

String convertScore(String raw) {
  final lines = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final out = <String>[];
  List<RegExpMatch> chords(String line) {
    final parts = RegExp(r'[^\s,|]+').allMatches(line).toList();
    return parts.every((m) => Chord.parse(m[0]!) != null) ? parts : [];
  }

  for (int i = 0; i < lines.length; i++) {
    final line = lines[i], clean = line.trim();
    final heading = RegExp(
      r'^\{(?:start_of_|s)(chorus|verse|bridge|oc|ov|ob)(?::\s*(.*))?\}$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (heading != null) {
      final name = heading[1]!.toLowerCase();
      out.add(
        '# ${heading[2] ?? (name == 'oc' || name == 'chorus'
                ? 'Приспів'
                : name == 'ov' || name == 'verse'
                ? 'Куплет'
                : 'Брідж')}',
      );
      continue;
    }
    if (RegExp(r'^\{(end_of_(verse|chorus|bridge)|eo[cvb])\}$').hasMatch(clean))
      continue;
    if (RegExp(
      r'^\[(Куплет|Приспів|Брідж|Вступ|Verse|Chorus|Bridge|Intro)( \d+)?\]$',
      caseSensitive: false,
    ).hasMatch(clean)) {
      out.add('# ${clean.substring(1, clean.length - 1)}');
      continue;
    }
    final row = chords(line);
    if (row.isEmpty) {
      out.add(line);
      continue;
    }
    final next = i + 1 < lines.length ? lines[i + 1] : '';
    if (!line.contains(',') &&
        !line.contains('|') &&
        next.trim().isNotEmpty &&
        chords(next).isEmpty &&
        !RegExp(r'^\s*[#{]').hasMatch(next) &&
        !next.contains('[')) {
      var lyric = next;
      for (final m in row.reversed) {
        final offset = m.start.clamp(0, lyric.length);
        lyric = lyric.replaceRange(offset, offset, '[${m[0]}]');
      }
      out.add(lyric);
      i++;
    } else {
      out.add(row.map((m) => '[${m[0]}]').join(' '));
    }
  }
  return out.join('\n');
}
