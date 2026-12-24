import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../library/vault.dart';
import '../library/models.dart';
import 'operations.dart';

class ExplorerItem {
  final String id;
  final bool folder;
  const ExplorerItem(this.id, {required this.folder});
}

class ExplorerPage extends StatefulWidget {
  final Future<bool> Function() onSave;
  final Future<void> Function(String?) onImport;
  final Future<void> Function(Track) onImportTrack;
  final Future<void> Function() onExport;
  final Future<void> Function(Track) onExportTrack;
  final Future<void> Function(Folder) onExportFolder;
  final Future<void> Function(Track) onOpen;
  final Future<bool> Function(Track, bool) onMoveTrack;

  const ExplorerPage({
    super.key,
    required this.onSave,
    required this.onImport,
    required this.onImportTrack,
    required this.onExport,
    required this.onExportTrack,
    required this.onExportFolder,
    required this.onOpen,
    required this.onMoveTrack,
  });

  @override
  State<ExplorerPage> createState() => _ExplorerPageState();
}

class _ExplorerPageState extends State<ExplorerPage> {
  final Library lib = libraryData;
  final search = TextEditingController();
  final selected = <String>{};
  String? folderId;
  bool inTrash = false, busy = false;
  String sortMode = 'name';
  late final operations = ExplorerOperations(
    library: lib,
    persist: persist,
    onMoveTrack: (track, toTrash) => widget.onMoveTrack(track, toTrash),
  );

  bool get mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Track? trackById(String id) {
    for (final track in lib.tracks) {
      if (track.id == id) return track;
    }
    return null;
  }

  List<Folder> get folderRows {
    final source = inTrash
        ? folderId == null
              ? lib.folders.where(
                  (f) => f.trash && !lib.isFolderTrashed(f.parentId),
                )
              : lib.childrenOf(folderId).where((f) => f.trash)
        : lib.childrenOf(folderId).where((f) => !f.trash);
    final query = search.text.trim().toLowerCase();
    final rows = source
        .where((f) => f.name.toLowerCase().contains(query))
        .toList();
    rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return rows;
  }

  List<Track> get trackRows {
    Iterable<Track> source;
    if (!inTrash) {
      source = lib.active.where((t) => t.folder == (folderId ?? ''));
    } else if (folderId == null) {
      source = lib.tracks.where(
        (t) => t.trash && !lib.isFolderTrashed(t.folder),
      );
    } else {
      source = lib.tracks.where(
        (t) =>
            t.folder == folderId && (t.trash || lib.isFolderTrashed(folderId)),
      );
    }
    final query = search.text.trim().toLowerCase();
    final rows = source
        .where((t) => t.song.title.toLowerCase().contains(query))
        .toList();
    rows.sort(
      (a, b) => sortMode == 'name'
          ? a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase())
          : b.lastOpened.compareTo(a.lastOpened),
    );
    return rows;
  }

  Future<bool> persist() async {
    if (busy) return false;
    setState(() => busy = true);
    try {
      return await widget.onSave();
    } catch (error, stackTrace) {
      debugPrint('Explorer save failed: $error\n$stackTrace');
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void message(String value) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(value),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          dismissDirection: DismissDirection.down,
        ),
      );
  }

  Future<void> createFolder() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Нова папка'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Назва папки'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Створити'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || name == null || name.isEmpty) return;
    late final Folder created;
    try {
      created = lib.createFolder(name, parentId: folderId);
    } catch (_) {
      message('Папка з такою назвою вже існує.');
      return;
    }
    if (!await persist()) {
      lib.folders.removeWhere((folder) => folder.id == created.id);
      message('Не вдалося зберегти папку.');
    }
  }

  Future<void> setFolderTrash(Folder item, bool trash) async {
    final tree = lib.folderTree(item.id);
    if (!await operations.setFolderTrash(item, trash)) {
      message('Не вдалося змінити кошик.');
      return;
    }
    setState(() {
      if (trash && tree.any((folder) => folder.id == folderId)) {
        folderId = null;
        inTrash = true;
        selected.clear();
      }
    });
  }

  Future<Set<String>?> resolveFolderDuplicates(Folder item) async {
    final duplicates = operations.findFolderDuplicates(item);
    if (duplicates.isEmpty) return <String>{};
    final restoreBoth = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Знайдено точні копії'),
        content: Text(
          'У бібліотеці вже є композиції з таким самим вмістом: ${duplicates.map((track) => track.song.title).toSet().join(', ')}. Можна відновити обидві копії або залишити ці файли в кошику.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Залишити в кошику'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Відновити обидві'),
          ),
        ],
      ),
    );
    if (!mounted || restoreBoth == null) return null;
    return restoreBoth
        ? <String>{}
        : duplicates.map((track) => track.id).toSet();
  }

  Future<void> restoreFolder(Folder item) async {
    final keepInBin = await resolveFolderDuplicates(item);
    if (!mounted || keepInBin == null) return;
    if (!await operations.restoreFolder(item, keepInBin: keepInBin)) {
      message('Не вдалося відновити папку.');
      return;
    }
    setState(() {
      inTrash = false;
      folderId = null;
      selected.clear();
    });
  }

  Future<void> purgeFolder(Folder item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Видалити «${item.name}» назавжди?'),
        content: const Text(
          'Папка, вкладені папки та композиції буде видалено. Після синхронізації документи композицій буде остаточно видалено з хмари; без мережі дія дочекається наступної синхронізації.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Видалити назавжди'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    if (!await operations.purgeFolder(item)) {
      message('Не вдалося остаточно видалити папку.');
      return;
    }
    setState(() {
      folderId = null;
      inTrash = true;
      selected.clear();
    });
  }

  Future<void> purgeTrack(Track track) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Видалити «${track.song.title}» назавжди?'),
        content: const Text(
          'Композиція, нотатки та історія зникнуть. Після синхронізації документ композиції буде остаточно видалено з хмари; без мережі дія дочекається наступної синхронізації.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Видалити назавжди'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    if (!await operations.purgeTrack(track)) {
      message('Не вдалося остаточно видалити композицію.');
    } else {
      selected.remove(track.id);
    }
    if (mounted) setState(() {});
  }

  Future<void> renameFolder(Folder item) async {
    final controller = TextEditingController(text: item.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Перейменувати папку'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Назва'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Зберегти'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final old = item.name;
    try {
      lib.renameFolder(item.id, name);
    } catch (_) {
      message('У цьому рівні вже є папка з такою назвою.');
      return;
    }
    if (!await persist()) {
      item.name = old;
      message('Не вдалося зберегти назву.');
    }
  }

  Future<void> moveFolderDialog(Folder item) async {
    final destinations = lib.folders
        .where(
          (folder) =>
              !folder.trash &&
              folder.id != item.id &&
              !lib.descendantsOf(item.id).any((child) => child.id == folder.id),
        )
        .toList();
    final destination = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Перемістити папку до')),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('Моя бібліотека'),
              onTap: () => Navigator.pop(ctx, ''),
            ),
            for (final folder in destinations)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(lib.folderPath(folder.id)),
                onTap: () => Navigator.pop(ctx, folder.id),
              ),
          ],
        ),
      ),
    );
    if (destination == null || !mounted) return;
    await dropItem(
      ExplorerItem(item.id, folder: true),
      targetFolder: destination.isEmpty ? null : destination,
    );
  }

  Future<void> manageFolder(Folder item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(item.name, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              if (!item.trash)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'import'),
                    icon: const Icon(Icons.file_upload_outlined),
                    label: const Text('Імпортувати в цю папку'),
                  ),
                ),
              if (!item.trash)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'export'),
                    icon: const Icon(Icons.file_download_outlined),
                    label: const Text('Експортувати папку'),
                  ),
                ),
              if (!item.trash)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'rename'),
                    icon: const Icon(Icons.drive_file_rename_outline),
                    label: const Text('Перейменувати'),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'move'),
                  icon: const Icon(Icons.drive_file_move_outlined),
                  label: Text(
                    item.trash ? 'Відновити до папки' : 'Перемістити',
                  ),
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () =>
                      Navigator.pop(ctx, item.trash ? 'restore' : 'trash'),
                  icon: Icon(item.trash ? Icons.restore : Icons.delete_outline),
                  label: Text(
                    item.trash ? 'Відновити папку' : 'Перемістити в кошик',
                  ),
                ),
              ),
              if (item.trash)
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'purge'),
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: const Text('Видалити назавжди'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'import') await widget.onImport(item.id);
    if (action == 'export') await widget.onExportFolder(item);
    if (action == 'trash') await setFolderTrash(item, true);
    if (action == 'restore') await restoreFolder(item);
    if (action == 'purge') await purgeFolder(item);
    if (action == 'rename') await renameFolder(item);
    if (action == 'move') await moveFolderDialog(item);
  }

  Future<void> dropItem(
    ExplorerItem item, {
    String? targetFolder,
    bool toTrash = false,
  }) async {
    if (busy) return;
    if (item.folder) {
      final folder = lib.folderById(item.id);
      if (folder == null) return;
      if (toTrash) {
        if (!folder.trash) await setFolderTrash(folder, true);
        return;
      }
      final keepInBin = folder.trash
          ? await resolveFolderDuplicates(folder)
          : <String>{};
      if (!mounted || keepInBin == null) return;
      final result = await operations.moveFolder(
        folder,
        targetFolder: targetFolder,
        keepInBin: keepInBin,
      );
      if (result.failure == ExplorerOperationFailure.destinationTrashed) {
        message('Спочатку віднови папку-призначення.');
      } else if (result.failure == ExplorerOperationFailure.invalidFolderMove) {
        message('Не можна перемістити папку сюди.');
      } else if (result.failure == ExplorerOperationFailure.saveFailed) {
        message('Не вдалося перемістити папку.');
      }
      // Keep the current explorer location after a successful folder move.
      return;
    }

    final track = trackById(item.id);
    if (track == null) return;
    final wasDeleted = track.trash || lib.isFolderTrashed(track.folder);
    final result = await operations.moveTrack(
      track,
      targetFolder: targetFolder,
      toTrash: toTrash,
    );
    if (!result.ok) {
      message(
        result.failure == ExplorerOperationFailure.destinationTrashed
            ? 'Спочатку віднови цю папку.'
            : 'Не вдалося перемістити композицію.',
      );
      return;
    }
    if (!mounted) return;
    if (wasDeleted && !toTrash) {
      setState(() {
        inTrash = false;
        folderId = null;
        selected.clear();
      });
    } else {
      setState(() {});
    }
  }

  Future<void> moveTrackDialog(Track track) async {
    final destinations = lib.folders.where((folder) => !folder.trash).toList();
    final destination = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Перемістити композицію до')),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('Моя бібліотека'),
              onTap: () => Navigator.pop(ctx, ''),
            ),
            for (final folder in destinations)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(lib.folderPath(folder.id)),
                onTap: () => Navigator.pop(ctx, folder.id),
              ),
          ],
        ),
      ),
    );
    if (destination == null || !mounted) return;
    await dropItem(
      ExplorerItem(track.id, folder: false),
      targetFolder: destination.isEmpty ? null : destination,
    );
  }

  Widget dropTarget({
    required Widget child,
    required String tooltip,
    String? folderTarget,
    bool trashTarget = false,
    bool rootTarget = false,
  }) {
    return DragTarget<ExplorerItem>(
      onWillAcceptWithDetails: (details) {
        if (trashTarget) return true;
        if (folderTarget != null && lib.isFolderTrashed(folderTarget))
          return false;
        if (details.data.folder && folderTarget != null) {
          return lib.canMoveFolder(details.data.id, folderTarget);
        }
        return true;
      },
      onAcceptWithDetails: (details) => dropItem(
        details.data,
        targetFolder: rootTarget ? null : folderTarget,
        toTrash: trashTarget,
      ),
      builder: (context, candidates, rejected) {
        final hovering = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: hovering
                ? Theme.of(context).colorScheme.primaryContainer
                : null,
            borderRadius: BorderRadius.circular(10),
            border: hovering
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  )
                : null,
          ),
          child: mobile ? child : Tooltip(message: tooltip, child: child),
        );
      },
    );
  }

  Widget dragSource(ExplorerItem item, Widget child) {
    final label = item.folder
        ? lib.folderById(item.id)?.name ?? 'Папка'
        : trackById(item.id)?.song.title ?? 'Композиція';
    final feedback = Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: ListTile(
          leading: Icon(item.folder ? Icons.folder : Icons.music_note),
          title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    if (mobile) {
      return LongPressDraggable<ExplorerItem>(
        data: item,
        feedback: feedback,
        hapticFeedbackOnStart: true,
        childWhenDragging: Opacity(opacity: .35, child: child),
        child: child,
      );
    }
    return Draggable<ExplorerItem>(
      data: item,
      feedback: feedback,
      childWhenDragging: Opacity(opacity: .35, child: child),
      child: child,
    );
  }

  Widget breadcrumb(
    String label, {
    String? target,
    bool trash = false,
    bool root = false,
  }) {
    return dropTarget(
      tooltip: trash ? 'Перемістити в кошик' : 'Перемістити сюди',
      folderTarget: target,
      trashTarget: trash,
      rootTarget: root,
      child: TextButton(
        onPressed: () => setState(() {
          inTrash = trash || (target != null && lib.isFolderTrashed(target));
          folderId = target;
          selected.clear();
        }),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  List<Widget> breadcrumbs() {
    final result = <Widget>[breadcrumb('Моя бібліотека', root: true)];
    if (inTrash) {
      result
        ..add(const Icon(Icons.chevron_right, size: 18))
        ..add(breadcrumb('Кошик', trash: true));
    }
    if (folderId != null) {
      final chain = <Folder>[];
      var current = lib.folderById(folderId);
      final seen = <String>{};
      while (current != null && seen.add(current.id)) {
        chain.insert(0, current);
        current = lib.folderById(current.parentId);
      }
      for (final item in chain) {
        result
          ..add(const Icon(Icons.chevron_right, size: 18))
          ..add(breadcrumb(item.name, target: item.id));
      }
    }
    return result;
  }

  Widget folderTile(Folder item) {
    final childFolders = lib
        .childrenOf(item.id)
        .where((f) => inTrash ? f.trash : !f.trash)
        .length;
    final childTracks = lib.tracks
        .where(
          (t) =>
              t.folder == item.id &&
              (inTrash ? (t.trash || lib.isFolderTrashed(item.id)) : !t.trash),
        )
        .length;
    final tile = Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(
          item.trash ? Icons.folder_delete_outlined : Icons.folder_outlined,
        ),
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('$childFolders папок · $childTracks композицій'),
        trailing: IconButton(
          tooltip: 'Дії з папкою',
          onPressed: () => manageFolder(item),
          icon: const Icon(Icons.more_vert),
        ),
        onTap: () => setState(() {
          folderId = item.id;
          selected.clear();
        }),
      ),
    );
    return dragSource(
      ExplorerItem(item.id, folder: true),
      dropTarget(
        tooltip: 'Перемістити всередину «${item.name}»',
        folderTarget: item.id,
        child: tile,
      ),
    );
  }

  Widget trackTile(Track track) {
    final deleted = track.trash || lib.isFolderTrashed(track.folder);
    final tile = Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: inTrash
            ? const Icon(Icons.delete_outline)
            : Checkbox(
                value: selected.contains(track.id),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    selected.add(track.id);
                  } else {
                    selected.remove(track.id);
                  }
                }),
              ),
        title: Text(
          track.song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          deleted
              ? 'У кошику · ${lib.folderPath(track.folder)}'
              : track.lastOpened == 0
              ? 'Ще не відкривалася'
              : 'Відкрито ${DateTime.fromMillisecondsSinceEpoch(track.lastOpened).toLocal()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: PopupMenuButton<String>(
          tooltip: 'Дії з композицією',
          onSelected: (value) async {
            if (value == 'trash') await widget.onMoveTrack(track, true);
            if (value == 'restore') await widget.onMoveTrack(track, false);
            if (value == 'purge') await purgeTrack(track);
            if (value == 'move') await moveTrackDialog(track);
            if (value == 'export') await widget.onExportTrack(track);
            if (value == 'import') await widget.onImportTrack(track);
            if (mounted) setState(() {});
          },
          itemBuilder: (_) => [
            if (!deleted)
              const PopupMenuItem(
                value: 'import',
                child: Text('Оновити з файлу'),
              ),
            if (!deleted)
              const PopupMenuItem(
                value: 'export',
                child: Text('Експортувати композицію'),
              ),
            if (!deleted)
              const PopupMenuItem(
                value: 'trash',
                child: Text('Перемістити в кошик'),
              ),
            if (track.trash && !lib.isFolderTrashed(track.folder))
              const PopupMenuItem(value: 'restore', child: Text('Відновити')),
            PopupMenuItem(
              value: 'move',
              child: Text(
                deleted ? 'Відновити до папки' : 'Перемістити в папку',
              ),
            ),
            if (deleted)
              const PopupMenuItem(
                value: 'purge',
                child: Text('Видалити назавжди'),
              ),
          ],
        ),
        onTap: deleted
            ? null
            : () async {
                await widget.onOpen(track);
                if (mounted) Navigator.pop(context);
              },
      ),
    );
    return dragSource(
      ExplorerItem(track.id, folder: false),
      dropTarget(
        tooltip: 'Перемістити композицію сюди',
        folderTarget: folderId,
        child: tile,
      ),
    );
  }

  Future<void> trashSelected() async {
    final remaining = <String>{};
    for (final id in selected.toList()) {
      final track = trackById(id);
      if (track == null) continue;
      final result = await operations.moveTrack(
        track,
        targetFolder: track.folder,
        toTrash: true,
      );
      if (!result.ok) remaining.add(id);
    }
    if (mounted) {
      setState(() {
        selected
          ..clear()
          ..addAll(remaining);
      });
    }
  }

  Future<void> clearTrash() async {
    if (!operations.hasTrash) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистити кошик?'),
        content: const Text(
          'Усі папки, композиції та історії буде видалено з цього пристрою назавжди. Хмарні документи композицій не видаляються автоматично; структура папок синхронізується окремо.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Очистити'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    if (!await operations.clearTrash()) {
      message('Не вдалося очистити кошик.');
      return;
    }
    setState(() {
      folderId = null;
      inTrash = true;
      selected.clear();
    });
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final folders = folderRows, tracks = trackRows;
    final trackHeaderIndex = folders.isNotEmpty ? folders.length + 1 : 0;
    final listItemCount =
        (folders.isNotEmpty ? folders.length + 1 : 0) +
        (tracks.isNotEmpty ? tracks.length + 1 : 0);
    return Scaffold(
      appBar: AppBar(
        title: Text(inTrash ? 'Кошик' : 'Файли'),
        actions: [
          if (!inTrash)
            dropTarget(
              tooltip: 'Перемістити в кошик',
              trashTarget: true,
              child: IconButton(
                tooltip: 'Кошик',
                onPressed: () => setState(() {
                  inTrash = true;
                  folderId = null;
                }),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          if (!inTrash)
            IconButton(
              tooltip: 'Нова папка',
              onPressed: busy ? null : createFolder,
              icon: const Icon(Icons.create_new_folder_outlined),
            ),
          if (inTrash)
            IconButton(
              tooltip: 'Очистити кошик',
              onPressed: busy ? null : clearTrash,
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          PopupMenuButton<String>(
            tooltip: 'Файли',
            onSelected: (value) async {
              if (value == 'import') {
                await widget.onImport(folderId);
                if (mounted) setState(() {});
              }
              if (value == 'export') await widget.onExport();
            },
            itemBuilder: (_) => [
              if (!inTrash)
                const PopupMenuItem(
                  value: 'import',
                  child: ListTile(
                    leading: Icon(Icons.file_upload_outlined),
                    title: Text('Імпортувати файли'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              const PopupMenuItem(
                value: 'export',
                child: ListTile(
                  leading: Icon(Icons.file_download_outlined),
                  title: Text('Експортувати бібліотеку'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: breadcrumbs()),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
          Card(
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
              child: Row(
                children: [
                  const Icon(Icons.search, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Пошук у цій папці',
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: sortMode,
                      isDense: true,
                      items: const [
                        DropdownMenuItem(value: 'name', child: Text('А—Я')),
                        DropdownMenuItem(
                          value: 'recent',
                          child: Text('Останні'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => sortMode = value ?? 'name'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (selected.isNotEmpty && !inTrash)
            Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text('Вибрано · ${selected.length}')),
                    TextButton(
                      onPressed: () => setState(() => selected.clear()),
                      child: const Text('Скасувати'),
                    ),
                    TextButton.icon(
                      onPressed: busy ? null : trashSelected,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('У кошик'),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
              itemCount: listItemCount == 0 ? 1 : listItemCount,
              itemBuilder: (context, index) {
                if (folders.isNotEmpty) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
                      child: Text(
                        'Папки (${folders.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    );
                  }
                  if (index <= folders.length) {
                    return folderTile(folders[index - 1]);
                  }
                }

                final trackIndex = index - trackHeaderIndex;
                if (tracks.isNotEmpty) {
                  if (trackIndex == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(6, 18, 6, 4),
                      child: Text(
                        'Композиції (${tracks.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    );
                  }
                  if (trackIndex > 0) {
                    return trackTile(tracks[trackIndex - 1]);
                  }
                }

                return Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      inTrash
                          ? 'Кошик порожній.'
                          : 'Тут поки порожньо. Створи папку або імпортуй композицію.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
