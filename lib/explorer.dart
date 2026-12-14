import 'package:flutter/material.dart';
import 'library.dart';

class ExplorerPage extends StatefulWidget {
  final Future<bool> Function() onSave;
  final Future<void> Function() onImport;
  final Future<void> Function() onExport;
  final Future<void> Function(Track track) onOpen;

  const ExplorerPage({
    super.key,
    required this.onSave,
    required this.onImport,
    required this.onExport,
    required this.onOpen,
  });

  @override
  State<ExplorerPage> createState() => _ExplorerPageState();
}

class _ExplorerPageState extends State<ExplorerPage> {
  final Library lib = libraryData;
  String? folderId;
  final selected = <String>{};
  bool busy = false;

  Folder? get folder => lib.folderById(folderId);
  List<Track> get folderTracks =>
      lib.active.where((track) => track.folder == (folderId ?? '')).toList()
        ..sort(
          (a, b) =>
              a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase()),
        );

  Future<bool> persist() async {
    if (busy) return false;
    setState(() => busy = true);
    final ok = await widget.onSave();
    if (mounted) setState(() => busy = false);
    return ok;
  }

  Future<void> createFolder() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Нова папка'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Назва папки'),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Створити'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || name == null || name.isEmpty) return;
    Folder created;
    try {
      created = lib.createFolder(name, parentId: folderId);
    } catch (_) {
      _message('Папка з такою назвою вже існує.');
      return;
    }
    if (!await persist()) {
      lib.folders.remove(created);
      _message('Не вдалося зберегти папку.');
      return;
    }
    if (mounted) setState(() => folderId = created.id);
  }

  Future<void> manageFolder(Folder item) async {
    final controller = TextEditingController(text: item.name);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(labelText: 'Назва папки'),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(context, 'rename'),
                child: const Text('Зберегти назву'),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pop(context, 'move'),
                icon: const Icon(Icons.drive_file_move_outlined),
                label: const Text('Перемістити папку'),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pop(context, 'delete'),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Видалити папку'),
              ),
            ],
          ),
        ),
      ),
    );
    final name = controller.text.trim();
    controller.dispose();
    if (!mounted || action == null) return;
    if (action == 'move') {
      final destination = await showModalBottomSheet<String?>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('Перемістити папку до')),
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Корінь бібліотеки'),
                onTap: () => Navigator.pop(context, ''),
              ),
              for (final target in lib.folders)
                if (target.id != item.id &&
                    !lib
                        .descendantsOf(item.id)
                        .any((child) => child.id == target.id))
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(lib.folderPath(target.id)),
                    onTap: () => Navigator.pop(context, target.id),
                  ),
            ],
          ),
        ),
      );
      if (destination == null || !mounted) return;
      final oldParent = item.parentId;
      final oldOrder = item.order;
      try {
        lib.moveFolder(item.id, destination.isEmpty ? null : destination);
      } catch (_) {
        _message('Не можна перемістити папку в це місце.');
        return;
      }
      if (!await persist()) {
        item.parentId = oldParent;
        item.order = oldOrder;
        _message('Не вдалося перемістити папку.');
        return;
      }
      if (mounted) setState(() {});
      return;
    }
    if (action == 'rename') {
      if (name.isEmpty) {
        _message('Назва папки не може бути порожньою.');
        return;
      }
      final previousName = item.name;
      try {
        lib.renameFolder(item.id, name);
      } catch (_) {
        _message('У цій папці вже є каталог із такою назвою.');
        return;
      }
      if (!await persist()) {
        item.name = previousName;
        _message('Не вдалося зберегти назву папки.');
        return;
      }
      if (mounted) setState(() {});
      return;
    }
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Видалити «${item.name}»?'),
        content: const Text(
          'Вкладені папки буде видалено, а композиції переміщено до батьківської папки. Самі композиції не видаляються.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Видалити папку'),
          ),
        ],
      ),
    );
    if (choice != true || !mounted) return;
    final parent = item.parentId ?? '';
    final previousFolderId = folderId;
    final ids = {item.id, ...lib.descendantsOf(item.id).map((f) => f.id)};
    final oldFolders = [for (final f in lib.folders) Folder.from(f.toJson())];
    final oldAssignments = {for (final t in lib.tracks) t: t.folder};
    for (final track in lib.tracks) {
      if (ids.contains(track.folder)) track.folder = parent;
    }
    lib.folders.removeWhere((f) => ids.contains(f.id));
    if (ids.contains(folderId)) folderId = item.parentId;
    if (!await persist()) {
      lib.folders
        ..clear()
        ..addAll(oldFolders);
      for (final entry in oldAssignments.entries) {
        entry.key.folder = entry.value;
      }
      folderId = previousFolderId;
      _message('Не вдалося видалити папку.');
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> moveTrack(Track track) async {
    final destination = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Перемістити до')),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('Коренева папка'),
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final item in lib.folders)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(lib.folderPath(item.id)),
                selected: track.folder == item.id,
                onTap: () => Navigator.pop(context, item.id),
              ),
          ],
        ),
      ),
    );
    if (destination == null || destination == track.folder || !mounted) return;
    final previous = track.folder;
    setState(() => track.folder = destination);
    if (!await persist()) {
      track.folder = previous;
      if (mounted) setState(() {});
      _message('Не вдалося перемістити композицію.');
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final children = lib.childrenOf(folderId);
    final songs = folderTracks;
    final selectedTracks = lib.active
        .where((t) => selected.contains(t.id))
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Провідник'),
        actions: [
          IconButton(
            tooltip: 'Нова папка',
            onPressed: busy ? null : createFolder,
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: 'Файли',
            onSelected: (value) async {
              if (value == 'import') {
                await widget.onImport();
                if (mounted) setState(() {});
              }
              if (value == 'export') await widget.onExport();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'import',
                child: ListTile(
                  leading: Icon(Icons.file_upload_outlined),
                  title: Text('Імпортувати файли'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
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
          Material(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'До батьківської папки',
                    onPressed: folderId == null
                        ? null
                        : () => setState(() => folderId = folder?.parentId),
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Expanded(
                    child: Text(
                      folderId == null
                          ? 'Моя бібліотека'
                          : lib.folderPath(folderId!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text('${children.length} папок · ${songs.length} композицій'),
                ],
              ),
            ),
          ),
          if (selectedTracks.isNotEmpty)
            Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text('Вибрано · ${selectedTracks.length}')),
                    TextButton(
                      onPressed: () => setState(() => selected.clear()),
                      child: const Text('Скасувати'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        await widget.onOpen(selectedTracks.first);
                        if (mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.play_arrow),
                      label: Text(
                        selectedTracks.length == 1
                            ? 'Відкрити'
                            : 'Відкрити першу',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              children: [
                if (folderId != null)
                  ListTile(
                    leading: const Icon(Icons.home_outlined),
                    title: const Text('Усі папки'),
                    onTap: () => setState(() => folderId = null),
                  ),
                for (final item in children)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(item.name),
                      subtitle: Text(
                        '${lib.childrenOf(item.id).length} папок · ${lib.active.where((t) => t.folder == item.id).length} композицій',
                      ),
                      trailing: IconButton(
                        tooltip: 'Керувати папкою',
                        onPressed: () => manageFolder(item),
                        icon: const Icon(Icons.more_vert),
                      ),
                      onTap: () => setState(() {
                        folderId = item.id;
                        selected.clear();
                      }),
                    ),
                  ),
                if (songs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
                    child: Text(
                      'Композиції',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                for (final track in songs)
                  Card(
                    child: ListTile(
                      leading: Checkbox(
                        value: selected.contains(track.id),
                        onChanged: (value) => setState(() {
                          if (value == true) {
                            selected.add(track.id);
                          } else {
                            selected.remove(track.id);
                          }
                        }),
                      ),
                      title: Text(track.song.title),
                      subtitle: Text(
                        track.lastOpened == 0
                            ? 'Ще не відкривалася'
                            : 'Відкрито ${DateTime.fromMillisecondsSinceEpoch(track.lastOpened).toLocal()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.music_note_outlined),
                      onTap: () async {
                        await widget.onOpen(track);
                        if (mounted) Navigator.pop(context);
                      },
                    ),
                  ),
                if (songs.isEmpty && children.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(36),
                    child: Center(
                      child: Text(
                        'Тут поки порожньо. Створи папку або імпортуй композицію.',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: selectedTracks.length == 1
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: OutlinedButton.icon(
                  onPressed: () => moveTrack(selectedTracks.first),
                  icon: const Icon(Icons.drive_file_move_outlined),
                  label: const Text('Перемістити вибрану композицію'),
                ),
              ),
            )
          : null,
    );
  }
}
