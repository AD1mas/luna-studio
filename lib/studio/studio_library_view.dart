part of 'studio.dart';

extension _StudioLibraryView on _StudioState {
  Widget library(bool drawer) {
    final rows = visibleTracks;
    void closeDrawer() {
      if (drawer) Navigator.pop(context);
    }

    return SafeArea(
      child: Column(
        children: [
          ListTile(
            leading: const OrbitMark(size: 38),
            trailing: const ThemeButton(),
            title: const Text(
              'Luna',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            onTap: () {
              closeDrawer();
              Navigator.popUntil(context, (route) => route.isFirst);
            },
          ),
          const Divider(height: 1),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  closeDrawer();
                  addSong();
                },
                icon: const Icon(Icons.add),
                label: const Text('Додати пісню'),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: TextField(
              controller: filter,
              onChanged: (_) => updateState(() {}),
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                hintText: 'Назва пісні',
                labelText: 'Пошук',
                floatingLabelBehavior: FloatingLabelBehavior.always,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: DropdownButtonFormField<String>(
              initialValue: sortMode,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Сортування',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'recent',
                  child: Text('Останні відкриті'),
                ),
                DropdownMenuItem(value: 'title', child: Text('Назва · А—Я')),
                DropdownMenuItem(
                  value: 'title_desc',
                  child: Text('Назва · Я—А'),
                ),
              ],
              onChanged: (value) =>
                  updateState(() => sortMode = value ?? 'recent'),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Композиції',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  '${rows.length}',
                  style: TextStyle(color: context.soft, fontSize: 12),
                ),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        filter.text.isEmpty
                            ? 'Тут з’являться твої композиції.'
                            : 'Нічого не знайдено.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.soft),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (_, index) {
                      final track = rows[index];
                      return ListTile(
                        dense: true,
                        selected: identical(selected, track),
                        selectedTileColor: context.colors.primaryContainer,
                        leading: Icon(
                          Icons.music_note_outlined,
                          color: identical(selected, track)
                              ? context.colors.primary
                              : context.violet,
                        ),
                        title: Text(
                          track.song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          track.lastOpened == 0
                              ? stateOf(track)
                              : 'Відкрито ${DateTime.fromMillisecondsSinceEpoch(track.lastOpened).hour.toString().padLeft(2, '0')}:${DateTime.fromMillisecondsSinceEpoch(track.lastOpened).minute.toString().padLeft(2, '0')} (${DateTime.fromMillisecondsSinceEpoch(track.lastOpened).day.toString().padLeft(2, '0')}.${DateTime.fromMillisecondsSinceEpoch(track.lastOpened).month.toString().padLeft(2, '0')}.${DateTime.fromMillisecondsSinceEpoch(track.lastOpened).year})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: context.soft, fontSize: 11),
                        ),
                        onTap: () {
                          closeDrawer();
                          openTrack(track);
                        },
                      );
                    },
                  ),
          ),
          if (lib.drafts.isNotEmpty)
            ListTile(
              dense: true,
              leading: const Icon(Icons.edit_note),
              title: const Text('Незбережені чернетки'),
              onTap: () {
                closeDrawer();
                recover();
              },
            ),

          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: const Text('Файли'),
            //subtitle: const Text('Папки, файли та імпорт'), ЦЕ ЗАЙВЕ
            onTap: () {
              closeDrawer();
              openExplorer();
            },
          ),
          ListTile(
            leading: const Icon(Icons.library_music_outlined),
            title: const Text('Музична майстерня'),
            subtitle: const Text('Акомпанемент · Гриф · Звук'),
            onTap: () {
              closeDrawer();
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MusicWorkspacePage()),
              );
            },
          ),
          const Divider(height: 1),
          if (kIsWeb)
            ListTile(
              leading: Icon(Icons.cloud_outlined, color: context.sea),
              title: Text(
                vault.uid.isEmpty
                    ? 'Гість · Увійти'
                    : 'Профіль · ${lib.pending} змін',
              ),
              onTap: () => cloud(drawer),
              trailing: vault.uid.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Синхронізувати все',
                      onPressed: busy
                          ? null
                          : () {
                              closeDrawer();
                              sync(true);
                            },
                      icon: const Icon(Icons.sync),
                    ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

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
                if (line.contains('['))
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
          Row(
            children: [
              Column(
                children: [
                  for (int j = 5; j >= 0; j--)
                    SizedBox(
                      height: 37,
                      width: 22,
                      child: Center(
                        child: Text(
                          notes[tuning[j] % 12],
                          style: TextStyle(color: context.soft),
                        ),
                      ),
                    ),
                  const SizedBox(height: 32),
                ],
              ),
              Expanded(
                child: Scrollbar(
                  controller: neck,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: neck,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (int n = 0; n <= 15; n++)
                          Column(
                            children: [
                              for (int j = 5; j >= 0; j--)
                                InkWell(
                                  onTap: () => sound([
                                    tuning[j] + n + capoOf(song.body),
                                  ]),
                                  child: Container(
                                    width: 49,
                                    height: 37,
                                    decoration: BoxDecoration(
                                      color: n == 0
                                          ? ink
                                          : const Color(0xff312c38),
                                      border: Border(
                                        right: BorderSide(
                                          width: n == 0 ? 3 : 1,
                                          color: Colors.white30,
                                        ),
                                      ),
                                    ),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        Container(
                                          height: .7 + (5 - j) * .27,
                                          color: Colors.white38,
                                        ),
                                        if (all
                                            ? c.tones.contains(
                                                (tuning[j] + n) % 12,
                                              )
                                            : f[j] == n)
                                          CircleAvatar(
                                            radius: 14,
                                            backgroundColor:
                                                (tuning[j] + n) % 12 == c.root
                                                ? mint
                                                : accent,
                                            child: Text(
                                              notes[(tuning[j] + n) % 12],
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: ink,
                                              ),
                                            ),
                                          )
                                        else if (!all && n == 0 && f[j] < 0)
                                          const Text(
                                            '×',
                                            style: TextStyle(
                                              color: Colors.white,
                                              backgroundColor: ink,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              SizedBox(
                                height: 32,
                                child: Text(
                                  '$n',
                                  style: TextStyle(
                                    height: 1.8,
                                    color: context.soft,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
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
