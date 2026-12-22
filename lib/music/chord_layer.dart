import 'music.dart';

/// An editor-only chord event anchored to a UTF-16 offset in plain lyrics.
///
/// Songs continue to serialize as the legacy inline [Am] notation. This
/// document keeps the editing surface separate without changing the stored
/// Song schema or breaking older imports, exports, sync, and playback.
class ChordAnchor {
  final int offset;
  final String chord;

  const ChordAnchor(this.offset, this.chord);
}

class ChordLayerDocument {
  String lyrics;
  final List<ChordAnchor> anchors;

  ChordLayerDocument._(this.lyrics, this.anchors);

  factory ChordLayerDocument.fromInline(String source) {
    final text = StringBuffer();
    final anchors = <ChordAnchor>[];
    var cursor = 0;
    for (final match in token.allMatches(source)) {
      final chord = match[1]!.trim();
      if (Chord.parse(chord) == null) continue;
      text.write(source.substring(cursor, match.start));
      anchors.add(ChordAnchor(text.length, chord));
      cursor = match.end;
    }
    text.write(source.substring(cursor));
    return ChordLayerDocument._(text.toString(), anchors);
  }

  void setLyrics(String value) => lyrics = value;

  List<ChordAnchor> copyAnchors() => [
    for (final anchor in anchors) ChordAnchor(anchor.offset, anchor.chord),
  ];

  void restoreAnchors(Iterable<ChordAnchor> snapshot) {
    anchors
      ..clear()
      ..addAll(snapshot.map((a) => ChordAnchor(a.offset, a.chord)));
    _sort();
  }

  /// Reconcile a normal text-field edit with existing chord positions.
  ///
  /// Flutter reports the complete new value and the previous selection gives
  /// the exact edit range when possible. A prefix/suffix diff is the fallback.
  /// Anchors in deleted/replaced text are removed; anchors after it move by the
  /// exact UTF-16 length delta. For a pure insertion,
  /// anchors at the insertion point follow the original text to the right.
  void applyTextEdit(
    String before,
    String after, {
    int? replacedStart,
    int? replacedEnd,
    int? insertedLength,
  }) {
    if (before == after) return;
    final oldUnits = before.codeUnits;
    final newUnits = after.codeUnits;
    var prefix = 0;
    var oldEnd = 0;
    var newEnd = 0;

    final start = replacedStart;
    final end = replacedEnd;
    final inserted = insertedLength;
    final exactEdit = start != null &&
        end != null &&
        inserted != null &&
        start >= 0 &&
        end >= start &&
        end <= before.length &&
        inserted >= 0 &&
        start + inserted <= after.length &&
        before.substring(0, start) == after.substring(0, start) &&
        before.substring(end) == after.substring(start + inserted);

    if (exactEdit) {
      prefix = start!;
      oldEnd = end!;
      newEnd = start! + inserted!;
    } else {
      final shortest = oldUnits.length < newUnits.length
          ? oldUnits.length
          : newUnits.length;
      while (prefix < shortest && oldUnits[prefix] == newUnits[prefix]) {
        prefix++;
      }

      var suffix = 0;
      while (suffix < oldUnits.length - prefix &&
          suffix < newUnits.length - prefix &&
          oldUnits[oldUnits.length - suffix - 1] ==
              newUnits[newUnits.length - suffix - 1]) {
        suffix++;
      }

      oldEnd = oldUnits.length - suffix;
      newEnd = newUnits.length - suffix;
    }
    final delta = newEnd - oldEnd;
    final moved = <ChordAnchor>[];
    for (final anchor in anchors) {
      if (anchor.offset < prefix) {
        moved.add(anchor);
      } else if (anchor.offset >= oldEnd) {
        moved.add(
          ChordAnchor(
            (anchor.offset + delta).clamp(0, newUnits.length).toInt(),
            anchor.chord,
          ),
        );
      }
      // Anchors inside replaced text are deliberately discarded. Undo
      // snapshots restore them if the user reverses the text edit.
    }
    lyrics = after;
    anchors
      ..clear()
      ..addAll(moved);
    _sort();
  }

  void add(int offset, String chord) {
    final clean = chord.trim();
    if (Chord.parse(clean) == null) return;
    anchors.add(ChordAnchor(offset.clamp(0, lyrics.length).toInt(), clean));
    _sort();
  }

  void update(ChordAnchor target, String chord) {
    final index = anchors.indexWhere((item) => identical(item, target));
    if (index < 0) return;
    final clean = chord.trim();
    if (clean.isEmpty) {
      anchors.removeAt(index);
    } else if (Chord.parse(clean) != null) {
      anchors[index] = ChordAnchor(target.offset, clean);
    }
    _sort();
  }

  void remove(ChordAnchor target) {
    anchors.removeWhere((item) => identical(item, target));
  }

  void move(ChordAnchor target, int offset) {
    final index = anchors.indexWhere((item) => identical(item, target));
    if (index < 0) return;
    anchors[index] = ChordAnchor(
      offset.clamp(0, lyrics.length).toInt(),
      target.chord,
    );
    _sort();
  }

  String toInline([String? currentLyrics]) {
    final source = currentLyrics ?? lyrics;
    final ordered = anchors.indexed
        .where((entry) =>
            entry.$2.offset >= 0 && entry.$2.offset <= source.length)
        .toList()
      ..sort((a, b) {
        final byOffset = a.$2.offset.compareTo(b.$2.offset);
        return byOffset != 0 ? byOffset : a.$1.compareTo(b.$1);
      });
    final result = StringBuffer();
    var cursor = 0;
    for (final entry in ordered) {
      final anchor = entry.$2;
      result.write(source.substring(cursor, anchor.offset));
      result.write('[${anchor.chord}]');
      cursor = anchor.offset;
    }
    result.write(source.substring(cursor));
    return result.toString();
  }

  void _sort() {
    final ordered = anchors.indexed.toList()
      ..sort((a, b) {
        final byOffset = a.$2.offset.compareTo(b.$2.offset);
        return byOffset != 0 ? byOffset : a.$1.compareTo(b.$1);
      });
    anchors
      ..clear()
      ..addAll(ordered.map((entry) => entry.$2));
  }
}
