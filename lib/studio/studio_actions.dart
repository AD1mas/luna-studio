part of 'studio.dart';

extension _StudioActions on _StudioState {
  Future<void> edit(
    bool fresh, {
    Song? draft,
    String? draftId,
    bool paste = false,
  }) async {
    if (busy) return;
    if (playing) loop();
    final id = draftId ?? newId();
    final result = await Navigator.push<Song>(
      context,
      MaterialPageRoute(
        builder: (_) => Editor(
          draft ?? (fresh ? Song('', '', '') : song),
          id,
          fresh ? 'Нова пісня' : stateOf(selected),
          paste: paste,
          original: fresh ? null : selected,
        ),
      ),
    );
    if (!mounted) return;
    if (result == null) {
      updateState(() {});
      return;
    }
    updateState(() {
      reset();
      if (fresh) {
        lib.tracks.add(
          Track(result, lastOpened: DateTime.now().millisecondsSinceEpoch),
        );
        current = tracks.length - 1;
        filter.clear();
      } else {
        selected.remember(song);
        selected.song = result;
      }
    });
    final savedDraft = lib.drafts.remove(id);
    if (!await save()) {
      if (savedDraft != null) lib.drafts[id] = savedDraft;
      return;
    }
    if (mounted && lib.afterSave && vault.uid.isNotEmpty && !selected.private)
      await sync(false);
  }

  Future<void> sync(bool all) async {
    if (busy) return;
    if (vault.uid.isEmpty) {
      await cloud(false);
      return;
    }
    if (playing) loop();
    updateState(() => busy = true);
    final keep = songs.isEmpty ? null : selected;
    await syncLibrary(context, only: all ? null : keep);
    if (!mounted) return;
    updateState(() {
      busy = false;
      reset();
      current = keep == null
          ? 0
          : tracks.indexOf(keep).clamp(0, tracks.length - 1);
    });
    info(syncMessage);
  }

  Future<void> addSong() async {
    await edit(true);
  }

  Future<void> purge(List<Track> items) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: Text(
          items.length == 1
              ? 'Видалити «${items.first.song.title}»?'
              : 'Очистити кошик?',
        ),
        content: Text(
          'Пісень до видалення · ${items.length}. З пристрою також зникнуть їхні нотатки та історія. Скасувати дію не можна. Хмарні копії залишаться. Лише новіші версії можуть з’явитися знову.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.colors.error,
              foregroundColor: ctx.colors.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_forever),
            label: const Text('Видалити назавжди'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    final old = [...lib.tracks], removed = {...lib.removed};
    updateState(() => busy = true);
    for (final t in items) {
      lib.purge(t);
    }
    final ok = await save();
    if (!ok) {
      lib.tracks
        ..clear()
        ..addAll(old);
      lib.removed
        ..clear()
        ..addAll(removed);
    }
    if (!mounted) return;
    updateState(() => busy = false);
    info(
      ok
          ? 'Видалено з пристрою · ${items.length}'
          : 'Видалення скасовано. Не вдалося зберегти зміни.',
    );
  }

  Future<void> importSongs(List<Song> batch) async {
    final seen = lib.tracks.map((t) => signature(t.song)).toSet();
    final names = lib.tracks
        .map((t) => t.song.title.trim().toLowerCase())
        .toSet();
    final add = <Song>[];
    int binMatches = 0, sameNames = 0;
    for (final song in batch) {
      if (!seen.add(signature(song))) {
        if (lib.tracks.any(
          (track) => track.trash && signature(track.song) == signature(song),
        )) {
          binMatches++;
        }
        continue;
      }
      if (!names.add(song.title.trim().toLowerCase())) sameNames++;
      add.add(song);
    }
    final choice = await showDialog<int>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: const Text('Імпорт пісень'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Нові · ${add.length}    Пропущено копій · ${batch.length - add.length}',
            ),
            if (binMatches > 0)
              Text('У кошику · $binMatches. Віднови їх окремо.'),
            if (sameNames > 0)
              Text(
                'Збігів назв · $sameNames. Різні версії збережуться окремо.',
              ),
            for (final s in add.take(10))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.music_note),
                title: Text(s.title),
              ),
            if (add.length > 10) Text('І ще ${add.length - 10}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Закрити'),
          ),
          if (binMatches > 0)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 1),
              child: const Text('Переглянути кошик'),
            ),
          if (add.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 2),
              child: Text('Додати · ${add.length}'),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 1) {
      await openExplorer();
      return;
    }
    final before = current;
    final added = add.map((song) => Track(song)).toList();
    updateState(() {
      busy = true;
      reset();
      current = tracks.length;
      lib.tracks.addAll(added);
    });
    final ok = await save();
    if (!ok) {
      lib.tracks.removeWhere(added.contains);
      current = before;
    }
    if (!mounted) return;
    updateState(() => busy = false);
    info(
      ok
          ? 'Додано пісень · ${add.length}'
          : 'Імпорт скасовано. Не вдалося записати дані.',
    );
  }

  List<Track> get visibleTracks {
    final rows = tracks
        .where((track) => matchesTitle(track.song.title, filter.text))
        .toList();
    switch (sortMode) {
      case 'title':
        rows.sort(
          (a, b) =>
              a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase()),
        );
        break;
      case 'title_desc':
        rows.sort(
          (a, b) =>
              b.song.title.toLowerCase().compareTo(a.song.title.toLowerCase()),
        );
        break;
      case 'recent':
      default:
        final order = {
          for (var index = 0; index < tracks.length; index++)
            tracks[index].id: index,
        };
        rows.sort((a, b) {
          final opened = b.lastOpened.compareTo(a.lastOpened);
          return opened != 0 ? opened : order[a.id]!.compareTo(order[b.id]!);
        });
        break;
    }
    return rows;
  }

  Future<void> openTrack(Track track) async {
    final index = tracks.indexOf(track);
    if (index < 0) return;
    updateState(() {
      reset();
      current = index;
      track.lastOpened = DateTime.now().millisecondsSinceEpoch;
    });
    await save();
  }

  Future<void> openExplorer() async {
    if (playing) loop();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ExplorerPage(
          onSave: save,
          onImport: () => backup(false),
          onExport: () => backup(true),
          onOpen: openTrack,
          onMoveTrack: (track, trash) async {
            await moveTrack(track, trash);
            return !lib.tracks.contains(track) || track.trash == trash;
          },
        ),
      ),
    );
    if (mounted) {
      updateState(() {
        current = tracks.isEmpty
            ? 0
            : current.clamp(0, tracks.length - 1).toInt();
      });
    }
  }

  Future<void> moveTrack(Track track, bool trash) async {
    if (busy || track.trash == trash || !lib.tracks.contains(track)) return;
    if (!trash &&
        tracks.any((t) => signature(t.song) == signature(track.song))) {
      info(
        'Точна копія вже є в бібліотеці. Можеш видалити зайву копію з кошика.',
      );
      await purge([track]);
      return;
    }
    final previous = current;
    reset();
    updateState(() {
      busy = true;
      track.trash = trash;
      current = trash
          ? (tracks.isEmpty ? 0 : current.clamp(0, tracks.length - 1))
          : tracks.indexOf(track);
    });
    final ok = await save();
    if (!ok) track.trash = !trash;
    if (!mounted) return;
    updateState(() {
      busy = false;
      if (!ok) current = previous;
      if (ok && !trash) filter.clear();
    });
    if (!ok) {
      info('Не вдалося записати зміни. Дію скасовано.');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(trash ? 'Пісню переміщено в кошик' : 'Пісню відновлено'),
        action: trash
            ? SnackBarAction(
                label: 'Повернути',
                onPressed: () {
                  if (mounted &&
                      lib == libraryData &&
                      lib.tracks.contains(track))
                    moveTrack(track, false);
                },
              )
            : null,
      ),
    );
  }

  Future<void> action(int value) async {
    if (value == 4) {
      await recover();
      return;
    }
    final t = selected;
    if (value == 0) {
      t.private = !t.private;
    }
    if (value == 1) {
      final old = await showDialog<Song>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Відновити попередню версію'),
          children: [
            for (final s in t.history)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, s),
                child: Text(
                  '${s.title} · ${s.bpm} BPM\n${s.body}',
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      );
      if (old == null || !mounted) return;
      reset();
      t.remember(t.song);
      t.song = cloneSong(old);
    }
    if (value == 2) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => LunaDialog(
          title: const Text('Перемістити в кошик?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline, size: 40, color: ctx.colors.error),
              const SizedBox(height: 12),
              Text(
                '«${t.song.title}» зникне з бібліотеки цього пристрою. Відновити пісню можна в кошику. Хмарна копія залишиться без змін.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Скасувати'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.delete_outline),
              label: const Text('У кошик'),
            ),
          ],
        ),
      );
      if (yes == true && mounted) await moveTrack(t, true);
      return;
    }
    updateState(() {});
    await save();
  }

  Future<void> backup(bool write, {bool single = false}) async {
    try {
      if (write) {
        await FilePicker.platform.saveFile(
          dialogTitle: 'Резервна копія',
          fileName: single
              ? 'Luna-song.json'
              : 'Luna-${DateTime.now().millisecondsSinceEpoch}.json',
          bytes: Uint8List.fromList(
            utf8.encode(single ? shareScore(song) : pack(songs)),
          ),
        );
      } else {
        final file = await FilePicker.platform.pickFiles(
          withData: true,
          type: FileType.custom,
          allowedExtensions: ['json', 'txt', 'cho', 'chordpro', 'crd', 'pro'],
        );
        if (file == null || !mounted) return;
        final src = file.files.single;
        final text = utf8.decode(src.bytes!);
        if (src.extension?.toLowerCase() == 'json') {
          await importSongs(unpack(text));
        } else {
          final title = RegExp(
            r'^\s*\{(?:title|t):\s*(.+?)\}\s*$',
            multiLine: true,
            caseSensitive: false,
          );
          final name = title.firstMatch(text)?[1] ?? src.name.split('.').first;
          await edit(
            true,
            draft: Song(
              name,
              convertScore(text.replaceFirst(title, '').trim()),
              '',
            ),
          );
        }
      }
    } catch (_) {
      info('Перевір файл. Підтримуються TXT і ChordPro у UTF-8 або JSON Luna.');
    }
  }

  Future<void> cloud(bool drawer) async {
    if (drawer) Navigator.pop(context);
    if (playing) loop();
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CloudPage()),
    );
    if (mounted)
      updateState(() {
        reset();
      });
  }
}
