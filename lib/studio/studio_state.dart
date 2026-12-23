part of 'studio.dart';

class Studio extends StatefulWidget {
  const Studio({super.key});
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
  bool mobileChordDockVisible = true;
  bool performanceMode = false;
  final List<GlobalKey> chordAnchors = [];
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
    ready = true;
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
        title: const Text('Незбережені чернетки'),
        children: [
          for (final e in lib.drafts.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, e.key),
              child: Text(e.value.title.isEmpty ? 'Без назви' : e.value.title),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Пізніше'),
          ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    final draft = lib.drafts[id]!;
    final restore = await showDialog<bool>(
      context: context,
      builder: (ctx) => LunaDialog(
        title: const Text('Відновити як окрему пісню?'),
        content: SingleChildScrollView(
          child: Text('${draft.title}\n${draft.body}\n${draft.memo}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Пізніше'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Відхилити'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Відновити'),
          ),
        ],
      ),
    );
    if (!mounted || restore == null) return;
    if (restore) {
      await edit(true, draft: draft, draftId: id);
    } else {
      lib.drafts.remove(id);
      await save();
    }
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
    performanceMode = false;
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
              color: Color(0x88121119),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    ),
  );
}
