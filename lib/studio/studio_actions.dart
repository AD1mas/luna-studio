part of 'studio.dart';

extension _StudioActions on _StudioState {
  Future<void> edit(
    bool fresh, {
    Song? draft,
    String? draftId,
    bool paste = false,
    String folder = '',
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
          Track(
            result,
            folder: folder,
            lastOpened: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        current = tracks.length - 1;
        filter.clear();
      } else {
        selected.remember(song);
        selected.song = result;
      }
    });
    final savedDraft = lib.drafts.remove(id);
    final savedTrashDraft = lib.draftTrash.remove(id);
    if (!await save()) {
      if (savedDraft != null) lib.drafts[id] = savedDraft;
      if (savedTrashDraft != null) lib.draftTrash[id] = savedTrashDraft;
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

  Future<void> editSongTempo() async {
    final controller = TextEditingController(
      text: song.bpm?.toString() ?? '',
    );
    String? error;
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, updateDialog) => AlertDialog(
          title: const Text('Темп пісні'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Якщо не знаєш темп, залиш поле порожнім. Для метронома можна окремо задати тимчасовий темп репетиції.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'BPM · 40–200',
                  errorText: error,
                ),
                onChanged: (_) => updateDialog(() => error = null),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Скасувати'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, -1),
              child: const Text('Не задано'),
            ),
            FilledButton(
              onPressed: () {
                final value = int.tryParse(controller.text.trim());
                if (value == null || value < 40 || value > 200) {
                  updateDialog(
                    () => error = 'Вкажи 40–200 або обери «Не задано».',
                  );
                  return;
                }
                Navigator.pop(ctx, value);
              },
              child: const Text('Зберегти'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (selected == null || !mounted) return;
    if (playing) await loop();
    updateState(() {
      song.bpm = selected < 0 ? null : selected;
      practiceBpm = null;
    });
    if (metronomeOn) {
      if (song.bpm == null) {
        metronomeTimer?.cancel();
        metronomePlayer.stop();
        updateState(() => metronomeOn = false);
      } else {
        startMetronome(song.bpm);
      }
    }
    await save();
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
          'Пісень до видалення · ${items.length}. З пристрою також зникнуть їхні нотатки та історія. Після синхронізації документи буде остаточно видалено з хмари. Якщо зараз немає мережі, видалення дочекається наступної синхронізації.',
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
    if (!mounted) return null;
    updateState(() => busy = false);
    info(
      ok
          ? 'Видалено з пристрою · ${items.length}'
          : 'Видалення скасовано. Не вдалося зберегти зміни.',
    );
    if (ok && vault.uid.isNotEmpty) await sync(true);
  }

  Future<bool?> importSongs(
    List<Song> batch, {
    String folder = '',
    Map<String, String>? folders,
    Map<String, String>? sourceIds,
    String? preferredTargetId,
    Set<String>? preserveMemoFor,
  }) async {
    final added = <Track>[];
    final updates = <(Track, Song, List<Song>)>[];
    var skipped = 0;
    var preferredUsed = false;

    for (final incoming in batch) {
      final usePreferred = !preferredUsed && preferredTargetId != null;
      if (usePreferred) preferredUsed = true;
      if (lib.tracks.any(
        (track) => signature(track.song) == signature(incoming),
      )) {
        skipped++;
        continue;
      }
      final sourceId = sourceIds?[signature(incoming)];
      final sourceMatches = sourceId == null
          ? <Track>[]
          : lib.active.where((track) => track.id == sourceId).toList();
      final preferredMatches = !usePreferred
          ? <Track>[]
          : lib.active.where((track) => track.id == preferredTargetId).toList();
      final matches = sourceMatches.isNotEmpty
          ? sourceMatches
          : preferredMatches.isNotEmpty
          ? preferredMatches
          : lib.active
                .where(
                  (track) =>
                      track.song.title.trim().toLowerCase() ==
                      incoming.title.trim().toLowerCase(),
                )
                .toList();

      if (matches.isNotEmpty) {
        Track? target;
        if (matches.length == 1) {
          target = matches.single;
        } else {
          target = await showDialog<Track>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text('Однакова назва · ${incoming.title}'),
              children: [
                for (final candidate in matches)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, candidate),
                    child: Text(
                      '${candidate.song.title}\n${candidate.folder.isEmpty ? 'Моя бібліотека' : lib.folderPath(candidate.folder)}',
                    ),
                  ),
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Не оновлювати'),
                ),
              ],
            ),
          );
        }
        if (!mounted) return null;
        if (matches.length > 1 && target == null) {
          skipped++;
          continue;
        }
        if (target != null) {
          final selectedTrack = target;
          final decision = await showDialog<int>(
            context: context,
            builder: (ctx) => LunaDialog(
              title: Text('Знайдено «${selectedTrack.song.title}»'),
              content: const Text(
                'Це може бути нова редакція наявної композиції. Можна порівняти тексти, додати окремою копією або пропустити файл.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 0),
                  child: const Text('Пропустити'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 1),
                  child: const Text('Додати копією'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 2),
                  child: const Text('Порівняти й оновити'),
                ),
              ],
            ),
          );
          if (!mounted || decision == null || decision == 0) {
            skipped++;
            continue;
          }
          if (decision == 2) {
            final mergeIncoming = cloneSong(incoming);
            if (preserveMemoFor?.contains(signature(incoming)) == true) {
              mergeIncoming.memo = selectedTrack.song.memo;
            }
            if (signature(mergeIncoming) == signature(selectedTrack.song)) {
              skipped++;
              continue;
            }
            final merged = await Navigator.push<Song>(
              context,
              MaterialPageRoute(
                builder: (_) => SongMergePage(
                  local: selectedTrack.song,
                  incoming: mergeIncoming,
                  base: selectedTrack.base,
                ),
              ),
            );
            if (!mounted) return null;
            if (merged == null) {
              skipped++;
              continue;
            }
            updates.add((
              selectedTrack,
              cloneSong(selectedTrack.song),
              [...selectedTrack.history],
            ));
            selectedTrack.remember(selectedTrack.song);
            selectedTrack.song = merged;
            continue;
          }
        }
      }
      added.add(
        Track(
          cloneSong(incoming),
          folder: folders?[signature(incoming)] ?? folder,
        ),
      );
    }

    if (added.isEmpty && updates.isEmpty) {
      info('Нових змін немає · пропущено $skipped');
      return false;
    }
    final previous = current;
    updateState(() {
      busy = true;
      reset();
      lib.tracks.addAll(added);
      if (added.isNotEmpty) current = tracks.length - 1;
    });
    final ok = await save();
    if (!ok) {
      lib.tracks.removeWhere(added.contains);
      for (final (track, oldSong, oldHistory) in updates) {
        track.song = oldSong;
        track.history = oldHistory;
      }
      current = previous;
    }
    if (!mounted) return null;
    updateState(() => busy = false);
    info(
      ok
          ? 'Імпортовано нових · ${added.length} · оновлено · ${updates.length} · пропущено · $skipped'
          : 'Імпорт скасовано. Початкові композиції не змінено.',
    );
    return ok ? true : null;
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
    if (!lib.tracks.contains(track) || track.trash) return;
    track.lastOpened = DateTime.now().millisecondsSinceEpoch;
    if (!await save() || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Studio(initialTrackId: track.id),
      ),
    );
  }

  Future<void> exportFolder(Folder folder) async =>
      exportBundle(folder: folder);

  Future<void> exportLibrary() async => exportBundle();

  Future<void> exportBundle({Folder? folder}) async {
    try {
      final tree = folder == null
          ? lib.folders.where((item) => !lib.isFolderTrashed(item.id)).toList()
          : lib
                .folderTree(folder.id)
                .where((item) => !lib.isFolderTrashed(item.id))
                .toList();
      final ids = tree.map((item) => item.id).toSet();
      final package = {
        'format': 'luna.bundle',
        'version': 1,
        'folders': [
          for (final item in tree)
            {
              ...item.toJson(includeTrash: false),
              if (folder != null && item.id == folder.id) 'parentId': null,
            },
        ],
        'songs': [
          for (final track in lib.active.where(
            (track) => folder == null
                ? (track.folder.isEmpty || ids.contains(track.folder))
                : ids.contains(track.folder),
          ))
            {
              'folder': track.folder,
              'id': track.id,
              'song': track.song.toJson(),
            },
        ],
      };
      await FilePicker.saveFile(
        dialogTitle: folder == null ? 'Експорт бібліотеки' : 'Експорт папки',
        fileName: folder == null
            ? 'Luna-library.luna.json'
            : 'Luna-${folder.name}.luna.json',
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(package))),
      );
    } catch (_) {
      info('Не вдалося експортувати дані.');
    }
  }

  Future<void> importFolderPackage(
    Map<String, dynamic> package,
    String destination,
  ) async {
    if (package['format'] != 'luna.bundle' ||
        package['version'] != 1 ||
        package['folders'] is! List ||
        package['songs'] is! List) {
      throw const FormatException();
    }
    final oldFolders = [...lib.folders];
    try {
      final folderMap = <String, String>{};
      final pending = [
        for (final raw in package['folders'] as List)
          Map<String, dynamic>.from(raw as Map),
      ];
      while (pending.isNotEmpty) {
        final ready = pending.where((raw) {
          final parent = raw['parentId'];
          return parent == null || folderMap.containsKey(parent);
        }).toList();
        if (ready.isEmpty) throw const FormatException();
        for (final raw in ready) {
          final oldId = raw['id'] as String;
          final parent = raw['parentId'] == null
              ? (destination.isEmpty ? null : destination)
              : folderMap[raw['parentId'] as String];
          final name = raw['name'] as String;
          final siblings = lib.childrenOf(parent);
          final existing = siblings.where(
            (item) =>
                !item.trash && item.name.toLowerCase() == name.toLowerCase(),
          );
          var importedName = name;
          var suffix = 2;
          while (existing.isEmpty &&
              siblings.any(
                (item) => item.name.toLowerCase() == importedName.toLowerCase(),
              )) {
            importedName = '$name (імпорт $suffix)';
            suffix++;
          }
          final target = existing.isNotEmpty
              ? existing.first
              : lib.createFolder(importedName, parentId: parent);
          folderMap[oldId] = target.id;
          pending.remove(raw);
        }
      }
      final imported = <Song>[];
      final destinations = <String, String>{};
      final sourceIds = <String, String>{};
      for (final raw in package['songs'] as List) {
        final item = Map<String, dynamic>.from(raw as Map);
        final sourceFolder = item['folder'] as String?;
        final folderId = sourceFolder == null || sourceFolder.isEmpty
            ? destination
            : folderMap[sourceFolder];
        if (folderId == null) throw const FormatException();
        final songJson = Map<String, dynamic>.from(item['song'] as Map);
        final parsed = unpack(
          jsonEncode({
            'version': 1,
            'songs': [songJson],
          }),
        ).single;
        imported.add(parsed);
        destinations[signature(parsed)] = folderId;
        if (item['id'] is String)
          sourceIds[signature(parsed)] = item['id'] as String;
      }
      final importedResult = imported.isEmpty
          ? false
          : await importSongs(
              imported,
              folders: destinations,
              sourceIds: sourceIds,
            );
      if (importedResult == null ||
          (importedResult == false && !await save())) {
        throw StateError('save-failed');
      }
    } catch (_) {
      lib.folders
        ..clear()
        ..addAll(oldFolders);
      rethrow;
    }
  }

  Future<void> openExplorer() async {
    if (playing) loop();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ExplorerPage(
          onSave: () async {
            final ok = await save();
            if (ok && vault.uid.isNotEmpty) await sync(true);
            return ok;
          },
          onImport: (folder) => backup(false, folder: folder ?? ''),
          onImportTrack: (track) =>
              backup(false, folder: track.folder, targetTrackId: track.id),
          onExport: exportLibrary,
          onExportTrack: (track) => backup(
            true,
            single: true,
            targetSong: track.song,
            targetTrackId: track.id,
          ),
          onExportFolder: exportFolder,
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
    if (vault.uid.isNotEmpty) await sync(true);
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        dismissDirection: DismissDirection.down,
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
    if (value == 3) {
      await backup(
        true,
        single: true,
        targetSong: song,
        targetTrackId: selected.id,
      );
      return;
    }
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
                  '${s.title} · ${bpmLabel(s.bpm)}\n${s.body}',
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

  Future<void> backup(
    bool write, {
    bool single = false,
    String folder = '',
    Song? targetSong,
    String? targetTrackId,
  }) async {
    try {
      if (write) {
        await FilePicker.saveFile(
          dialogTitle: 'Резервна копія',
          fileName: single
              ? 'Luna-song.json'
              : 'Luna-${DateTime.now().millisecondsSinceEpoch}.json',
          bytes: Uint8List.fromList(
            utf8.encode(
              single
                  ? jsonEncode({
                      'format': 'luna.song',
                      'version': 1,
                      'id': targetTrackId,
                      'memoIncluded': false,
                      'song': unpack(
                        shareScore(targetSong ?? song),
                      ).single.toJson(),
                    })
                  : pack(songs),
            ),
          ),
        );
      } else {
        final src = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['json', 'txt', 'cho', 'chordpro', 'crd', 'pro'],
        );
        if (src == null || !mounted) return;
        final text = utf8.decode(await src.readAsBytes());
        if (src.extension?.toLowerCase() == 'json') {
          final decoded = jsonDecode(text);
          if (decoded is Map && decoded['format'] == 'luna.bundle') {
            await importFolderPackage(
              Map<String, dynamic>.from(decoded),
              folder,
            );
          } else if (decoded is Map && decoded['format'] == 'luna.song') {
            if (decoded['version'] != 1 || decoded['song'] is! Map) {
              throw const FormatException();
            }
            final parsed = unpack(
              jsonEncode({
                'version': 1,
                'songs': [decoded['song']],
              }),
            ).single;
            await importSongs(
              [parsed],
              folder: folder,
              sourceIds: decoded['id'] is String
                  ? {signature(parsed): decoded['id'] as String}
                  : null,
              preferredTargetId: targetTrackId,
              preserveMemoFor: decoded['memoIncluded'] == false
                  ? {signature(parsed)}
                  : null,
            );
          } else {
            await importSongs(
              unpack(text),
              folder: folder,
              preferredTargetId: targetTrackId,
            );
          }
        } else {
          final title = RegExp(
            r'^\s*\{(?:title|t):\s*(.+?)\}\s*$',
            multiLine: true,
            caseSensitive: false,
          );
          final name = title.firstMatch(text)?[1] ?? src.name.split('.').first;
          if (targetTrackId != null) {
            final incoming = Song(
              name,
              convertScore(text.replaceFirst(title, '').trim()),
              '',
            );
            await importSongs(
              [incoming],
              folder: folder,
              preferredTargetId: targetTrackId,
              preserveMemoFor: {signature(incoming)},
            );
            return;
          }
          await edit(
            true,
            folder: folder,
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
