part of 'studio.dart';

extension _StudioLibraryView on _StudioState {
  String uniqueChordCountLabel(int count) {
    final lastTwo = count % 100;
    final last = count % 10;
    if (last == 1 && lastTwo != 11) return '$count різний акорд';
    if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) {
      return '$count різні акорди';
    }
    return '$count різних акордів';
  }

  String rhythmLabel(String type, List<String> pattern) {
    const symbols = {'down': '↓', 'up': '↑', 'mute': '×', 'rest': '—'};
    final values = pattern
        .map((value) {
          if (type == 'strum') return symbols[value] ?? value;
          return value;
        })
        .join('   ');
    return '${type == 'strum' ? 'Бій' : 'Перебір'} · $values';
  }

  Widget sheet() {
    int ix = 0;
    final lines = <Widget>[];
    for (final line in song.body.split('\n')) {
      if (capoLine.hasMatch(line)) continue;
      final heading = section.firstMatch(line);
      if (heading != null) {
        final sectionName = heading[1]!.trim();
        final override = song.sectionRhythms[sectionName];
        if (override is Map) {
          final type = override['type'] as String? ?? song.rhythmType;
          final pattern = List<String>.from(override['pattern'] ?? const []);
          if (pattern.isNotEmpty) {
            lines.add(
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(
                  rhythmLabel(type, pattern),
                  style: TextStyle(color: context.sea, fontSize: 12),
                ),
              ),
            );
          }
        }
        lines.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Text(
              heading[1]!.trim().toUpperCase(),
              style: TextStyle(
                color: context.soft,
                fontSize: 12,
                letterSpacing: 1.8,
              ),
            ),
          ),
        );
        continue;
      }
      final words = <Widget>[];
      String? chord;
      for (final text
          in line
              .splitMapJoin(token, onMatch: (m) => '\u0001${m[1]}\u0001')
              .split('\u0001')
              .asMap()
              .entries) {
        if (text.key.isOdd) {
          chord = Chord.parse(text.value, song.shift)?.label;
          if (chord == null) words.add(Text('[${text.value}]'));
          continue;
        }
        final i = chord == null ? -1 : ix++;
        final parts = text.value.split(' ');
        if (i >= 0 && parts.length > 1 && parts.first.length < 3) {
          parts[0] = '${parts[0]} ${parts[1]}';
          parts.removeAt(1);
        }
        for (int k = 0; k < parts.length; k++) {
          final has = k == 0 && i >= 0;
          if (!has && parts[k].isEmpty && k == parts.length - 1) continue;
          words.add(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showChords && line.contains('['))
                  SizedBox(
                    height: 31,
                    child: has
                        ? InkWell(
                            onTap: () => hit(i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: i == pos
                                    ? context.violet
                                    : context.violet.withAlpha(22),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                chord!,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: i == pos
                                      ? context.colors.onPrimary
                                      : context.violet,
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                if (parts[k].isNotEmpty || k < parts.length - 1)
                  Text(
                    parts[k] + (k < parts.length - 1 ? ' ' : ''),
                    style: TextStyle(fontSize: 18 * textScale, height: 1.6),
                  ),
              ],
            ),
          );
        }
      }
      lines.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(runSpacing: 5, children: words),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...lines,
        if (song.memo.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: context.sea, width: 2)),
            ),
            child: Text(
              song.memo,
              style: TextStyle(
                color: context.soft,
                height: 1.5,
                fontSize: 14 * textScale,
              ),
            ),
          ),
      ],
    );
  }

  Widget lab(Chord c) {
    final f = fingering(c);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.paper,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq, color: context.sea),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Гітарна лабораторія',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                ),
              ),
              IconButton(
                tooltip: lib.muted ? 'Акорди заглушено' : 'Зіграти',
                onPressed: () => hit(pos),
                icon: Icon(
                  lib.muted ? Icons.volume_off : Icons.volume_up_outlined,
                ),
              ),
            ],
          ),
          const Divider(height: 28),
          Wrap(
            alignment: WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(
                c.label,
                style: TextStyle(
                  fontSize: 32,
                  color: context.violet,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                c.tones.map((v) => notes[v]).join('   ·   '),
                style: TextStyle(color: context.soft),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            children: [
              for (int i = 0; i < c.shapes.length; i++)
                ChoiceChip(
                  label: Text('Вар. ${i + 1}'),
                  selected: f.join(",") == c.shapes[i].join(","),
                  onSelected: (_) {
                    selected.fingers[c.label] = [...c.shapes[i]];
                    save();
                    hit(pos);
                  },
                ),
              ActionChip(
                avatar: const Icon(Icons.tune),
                label: const Text('Своя'),
                onPressed: () => custom(c),
              ),
            ],
          ),
          Text(
            'Аплікатура · ${f.map((v) => v < 0 ? '×' : v).join('   ')}',
            style: TextStyle(color: context.sea),
          ),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Аплікатура')),
              ButtonSegment(value: true, label: Text('Усі ноти')),
            ],
            selected: {all},
            showSelectedIcon: false,
            onSelectionChanged: (s) => updateState(() => all = s.first),
          ),
          const SizedBox(height: 16),
          FretboardView(
            controller: neck,
            fingering: f,
            highlightPitchClasses: all ? c.tones.toSet() : null,
            rootPitchClass: c.root,
            showAllNotes: all,
            mutedMarkers: !all,
            onNoteTap: (midi) => sound([midi + capoOf(song.body)]),
          ),
          const SizedBox(height: 12),
          Text(
            'М’ятним позначено основний тон. Натисни на струну, щоб почути ноту. Гриф гортай убік.',
            style: TextStyle(color: context.soft, height: 1.45, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget step(
    String label,
    int value,
    int min,
    int max,
    ValueChanged<int> change,
  ) => Container(
    decoration: BoxDecoration(
      color: context.paper,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: value <= min ? null : () => change(value - 1),
          icon: const Icon(Icons.remove, size: 18),
        ),
        Text('$label  ${label == 'Тон' && value > 0 ? '+' : ''}$value'),
        IconButton(
          onPressed: value >= max ? null : () => change(value + 1),
          icon: const Icon(Icons.add, size: 18),
        ),
      ],
    ),
  );
}

String _librarySongKeyLabel(Song song) {
  const roots = [
    'C',
    'C♯',
    'D',
    'D♯',
    'E',
    'F',
    'F♯',
    'G',
    'G♯',
    'A',
    'A♯',
    'B',
  ];
  final root = song.keyRoot;
  final mode = song.keyMode;
  if (root == null || mode == null || root < 0 || root > 11) {
    return 'Не задана';
  }
  return '${roots[root]} ${mode == MusicalMode.major ? 'мажор' : 'мінор'}';
}
