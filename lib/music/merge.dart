import 'dart:convert';
import 'book.dart';

class MergeConflict {
  final String field;
  final String base;
  final String local;
  final String incoming;

  const MergeConflict({
    required this.field,
    required this.base,
    required this.local,
    required this.incoming,
  });
}

class SongMergeResult {
  final Song merged;
  final List<MergeConflict> conflicts;

  const SongMergeResult(this.merged, this.conflicts);

  bool get hasConflicts => conflicts.isNotEmpty;
}

class _Edit {
  final int start, end;
  final List<String> replacement;
  const _Edit(this.start, this.end, this.replacement);
}

List<_Edit> _diff(List<String> base, List<String> changed) {
  final n = base.length, m = changed.length;
  if (n * m > 250000) {
    if (base.join('\n') == changed.join('\n')) return [];
    var prefix = 0;
    while (prefix < n && prefix < m && base[prefix] == changed[prefix]) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < n - prefix &&
        suffix < m - prefix &&
        base[n - suffix - 1] == changed[m - suffix - 1]) {
      suffix++;
    }
    return [_Edit(prefix, n - suffix, changed.sublist(prefix, m - suffix))];
  }

  final lcs = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      lcs[i][j] = base[i] == changed[j]
          ? lcs[i + 1][j + 1] + 1
          : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }

  final edits = <_Edit>[];
  var i = 0, j = 0;
  int? start;
  var removed = 0;
  final inserted = <String>[];

  void flush() {
    if (start != null)
      edits.add(_Edit(start!, start! + removed, [...inserted]));
    start = null;
    removed = 0;
    inserted.clear();
  }

  while (i < n || j < m) {
    if (i < n && j < m && base[i] == changed[j]) {
      flush();
      i++;
      j++;
    } else {
      start ??= i;
      if (j < m && (i == n || lcs[i][j + 1] > lcs[i + 1][j])) {
        inserted.add(changed[j++]);
      } else if (i < n) {
        removed++;
        i++;
      } else {
        inserted.add(changed[j++]);
      }
    }
  }
  flush();
  return edits;
}

bool _overlaps(_Edit a, _Edit b) {
  if (a.start == a.end && b.start == b.end) return a.start == b.start;
  if (a.start == a.end) return a.start > b.start && a.start < b.end;
  if (b.start == b.end) return b.start > a.start && b.start < a.end;
  return a.start < b.end && b.start < a.end;
}

String _mergeText(
  String baseText,
  String localText,
  String incomingText,
  List<MergeConflict> conflicts,
) {
  if (localText == incomingText) return localText;
  if (localText == baseText) return incomingText;
  if (incomingText == baseText) return localText;

  final base = baseText.split('\n');
  final local = _diff(base, localText.split('\n'));
  final incoming = _diff(base, incomingText.split('\n'));
  final accepted = <_Edit>[...local];
  final usedIncoming = <_Edit>[];

  for (final remote in incoming) {
    final collisions = local.where((edit) => _overlaps(edit, remote)).toList();
    if (collisions.isEmpty) {
      usedIncoming.add(remote);
      continue;
    }
    final same =
        collisions.length == 1 &&
        collisions.single.start == remote.start &&
        collisions.single.end == remote.end &&
        collisions.single.replacement.join('\n') ==
            remote.replacement.join('\n');
    if (!same) {
      conflicts.add(
        MergeConflict(
          field: 'Текст',
          base: base.sublist(remote.start, remote.end).join('\n'),
          local: collisions.map((e) => e.replacement.join('\n')).join('\n'),
          incoming: remote.replacement.join('\n'),
        ),
      );
    }
  }

  accepted.addAll(usedIncoming);
  accepted.sort((a, b) {
    final byStart = b.start.compareTo(a.start);
    return byStart != 0 ? byStart : b.end.compareTo(a.end);
  });
  final result = [...base];
  for (final edit in accepted) {
    result.replaceRange(edit.start, edit.end, edit.replacement);
  }
  return result.join('\n');
}

SongMergeResult mergeSongs(Song base, Song local, Song incoming) {
  final conflicts = <MergeConflict>[];

  T choose<T>(String field, T oldValue, T localValue, T incomingValue) {
    if (localValue == incomingValue) return localValue;
    if (localValue == oldValue) return incomingValue;
    if (incomingValue == oldValue) return localValue;
    conflicts.add(
      MergeConflict(
        field: field,
        base: '$oldValue',
        local: '$localValue',
        incoming: '$incomingValue',
      ),
    );
    return localValue;
  }

  final body = _mergeText(base.body, local.body, incoming.body, conflicts);
  final segmentsJson = choose(
    'Структура сегментів',
    jsonEncode(base.segments),
    jsonEncode(local.segments),
    jsonEncode(incoming.segments),
  );
  final merged = Song(
    choose('Назва', base.title, local.title, incoming.title),
    body,
    choose('Нотатки', base.memo, local.memo, incoming.memo),
    shift: choose('Тональність', base.shift, local.shift, incoming.shift),
    bpm: choose('Темп', base.bpm, local.bpm, incoming.bpm),
    meterNumerator: choose(
      'Чисельник розміру',
      base.meterNumerator,
      local.meterNumerator,
      incoming.meterNumerator,
    ),
    meterDenominator: choose(
      'Знаменник розміру',
      base.meterDenominator,
      local.meterDenominator,
      incoming.meterDenominator,
    ),
    rhythmType: choose(
      'Тип ритму',
      base.rhythmType,
      local.rhythmType,
      incoming.rhythmType,
    ),
    genre: choose('Жанр', base.genre, local.genre, incoming.genre),
    keyRoot: choose('Тоніка', base.keyRoot, local.keyRoot, incoming.keyRoot),
    keyMode: choose(
      'Лад тональності',
      base.keyMode,
      local.keyMode,
      incoming.keyMode,
    ),
    rhythmPattern: choose(
      'Патерн ритму',
      base.rhythmPattern.join('|'),
      local.rhythmPattern.join('|'),
      incoming.rhythmPattern.join('|'),
    ).split('|').where((part) => part.isNotEmpty).toList(),
    sectionRhythms:
        choose(
              'Ритми частин',
              jsonEncode(base.sectionRhythms),
              jsonEncode(local.sectionRhythms),
              jsonEncode(incoming.sectionRhythms),
            ) ==
            jsonEncode(local.sectionRhythms)
        ? Map<String, dynamic>.from(local.sectionRhythms)
        : Map<String, dynamic>.from(incoming.sectionRhythms),
    segments: segmentsJson == 'null'
        ? null
        : Map<String, dynamic>.from(jsonDecode(segmentsJson) as Map),
  );
  return SongMergeResult(merged, conflicts);
}
