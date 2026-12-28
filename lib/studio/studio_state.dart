part of 'studio.dart';

class Studio extends StatefulWidget {
  final bool openFilesOnStart;
  final String? initialTrackId;
  const Studio({
    super.key,
    this.openFilesOnStart = false,
    this.initialTrackId,
  });
  @override
  State<Studio> createState() => _StudioState();
}

class _StudioState extends State<Studio> with SingleTickerProviderStateMixin {
  final player = AudioPlayer(),
      metronomePlayer = AudioPlayer(),
      page = ScrollController(),
      neck = ScrollController();
  Ticker? scrollTicker;
  Duration? lastScrollTick;
  Timer? metronomeTimer;
  bool metronomeOn = false;
  int metronomeBeat = 0;
  final cache = <String, Uint8List>{};
  final lib = libraryData;
  List<Track> get tracks => lib.active;
  List<Song> get songs => tracks.map((t) => t.song).toList();
  Track get selected => tracks[current];
  bool busy = false;
  final filter = TextEditingController();
  int current = 0, pos = 0;
  int? practiceBpm;
  bool showChords = true;
  bool playing = false, all = false, ready = false, blocked = false;
  String sortMode = 'recent';
  Timer? timer, scrollTimer;
  double textScale = 1.0, scrollSpeed = 6;
  bool autoScroll = false, scrollControlsVisible = false;
  bool mobileChordExpanded = false;
  Song get song => songs[current];
  void info(String s) {
    if (mounted)
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(s),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            dismissDirection: DismissDirection.down,
          ),
        );
  }

  @override
  void initState() {
    super.initState();
    scrollTicker = createTicker(scrollFrame);
    load();
  }

  void load() {
    final initialTrackId = widget.initialTrackId;
    if (initialTrackId != null) {
      final index = tracks.indexWhere((track) => track.id == initialTrackId);
      if (index >= 0) current = index;
    }
    ready = true;
    if (widget.openFilesOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          openExplorer().whenComplete(() {
            if (mounted && widget.openFilesOnStart) Navigator.pop(context);
          });
        }
      });
      return;
    }
    if (lib.drafts.isNotEmpty)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) recover();
      });
  }

  Future<bool> save() async {
    try {
      await commit();
      if (mounted) setState(() => blocked = false);
      return true;
    } catch (_) {
      if (mounted) setState(() => blocked = true);
      return false;
    }
  }

  Future<void> recover() async {
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Чернетки'),
        children: [
          for (final entry in lib.drafts.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text(entry.value.title.isEmpty ? 'Без назви' : entry.value.title),
            ),
          if (lib.draftTrash.isNotEmpty)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, '__draft_trash__'),
              child: Text('Кошик чернеток · ${lib.draftTrash.length}'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Пізніше'),
          ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    if (id == '__draft_trash__') {
      await recoverDraftTrash();
      return;
    }
    final draft = lib.drafts[id];
    if (draft == null) return;
    final restore = await showDialog<bool>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: const Text('Відновити як окрему пісню?'),
        content: SingleChildScrollView(
          child: Text('${draft.title}\n${draft.body}\n${draft.memo}'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Пізніше')),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('До кошика')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Відновити')),
        ],
      ),
    );
    if (!mounted || restore == null) return;
    if (restore) {
      await edit(true, draft: draft, draftId: id);
    } else {
      lib.discardDraft(id);
      if (await save()) {
        info('Чернетку переміщено до локального кошика.');
      } else {
        lib.draftTrash.remove(id);
        lib.drafts[id] = draft;
      }
    }
  }

  Future<void> recoverDraftTrash() async {
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Кошик чернеток'),
        children: [
          for (final entry in lib.draftTrash.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text(entry.value.title.isEmpty ? 'Без назви' : entry.value.title),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '__clear_draft_trash__'),
            child: const Text('Очистити кошик'),
          ),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: const Text('Назад')),
        ],
      ),
    );
    if (id == null || !mounted) return;
    if (id == '__clear_draft_trash__') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => LunaDialog(
          title: const Text('Очистити кошик чернеток?'),
          content: const Text('Ці локальні копії буде видалено назавжди. На хмару вони не завантажуються.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Назад')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Видалити')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final previous = Map<String, Song>.from(lib.draftTrash);
      lib.draftTrash.clear();
      if (await save()) {
        info('Кошик чернеток очищено.');
      } else {
        lib.draftTrash.addAll(previous);
      }
      return;
    }
    final draft = lib.restoreDraft(id);
    if (draft == null) return;
    if (!await save()) {
      lib.drafts.remove(id);
      lib.draftTrash[id] = draft;
      return;
    }
    await edit(true, draft: draft, draftId: id);
  }

  @override
  void dispose() {
    timer?.cancel();
    scrollTimer?.cancel();
    metronomeTimer?.cancel();
    scrollTicker?.dispose();
    filter.dispose();
    player.dispose();
    metronomePlayer.dispose();
    page.dispose();
    neck.dispose();
    super.dispose();
  }

  void reset() {
    timer?.cancel();
    scrollTimer?.cancel();
    scrollTicker?.stop();
    lastScrollTick = null;
    metronomeTimer?.cancel();
    metronomePlayer.stop();
    metronomeOn = false;
    autoScroll = false;
    scrollControlsVisible = false;
    mobileChordExpanded = false;
    playing = false;
    practiceBpm = null;
    pos = 0;
    if (page.hasClients) page.jumpTo(0);
    if (neck.hasClients) neck.jumpTo(0);
  }

  void updateState(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Stack(
      children: [
        AbsorbPointer(
          absorbing: busy,
          child: LayoutBuilder(
            builder: (ctx, box) => studio(ctx, box.maxWidth),
          ),
        ),
        if (busy)
          const Positioned.fill(
            child: ColoredBox(
              color: LunaPalette.modalScrim,
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    ),
  );
}
