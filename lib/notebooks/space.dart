import '../shared/appearance.dart';
import '../shared/palette.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/art.dart';
import '../sync/cloud.dart';
import '../library/vault.dart';
import '../studio/studio.dart';
import '../music_space/page.dart';
import '../install.dart' if (dart.library.js_interop) '../install_web.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../version.dart';

const sections = {
  'stories': (
    'Тексти',
    Icons.auto_stories_outlined,
    'Оповідання та вірші',
    LunaPalette.storyPeach,
  ),
  'worlds': ('Світи', Icons.public, 'Місця та персонажі', mint),
  'ideas': ('Ідеї', Icons.lightbulb_outline, 'Задуми на потім', accent),
};

class Space extends StatelessWidget {
  const Space({super.key});
  Future<int> count(String key) async {
    return key == 'music'
        ? libraryData.active.length
        : libraryData.notes[key]?.length ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final recentTracks = [...libraryData.active]
      ..sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
    final recentTrack = recentTracks.isEmpty ? null : recentTracks.first;
    ModalRoute.isCurrentOf(context);
    Widget amount(String key) => FutureBuilder<int>(
      future: count(key),
      builder: (_, s) => Text(
        s.hasError
            ? '?'
            : s.hasData
            ? '${s.data}'
            : '…',
        style: TextStyle(
          color: key == 'music' ? muted : context.soft,
          fontSize: 15,
        ),
      ),
    );
    void open(String key) => Navigator.pushNamed(context, '/$key');
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1050),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.all(w < 650 ? 18 : 44),
              children: [
                Row(
                  children: [
                    const OrbitMark(size: 38),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Luna',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const ThemeButton(),
                    if (kIsWeb)
                      TextButton.icon(
                        icon: Icon(
                          w < 650
                              ? Icons.install_mobile_outlined
                              : Icons.install_desktop_outlined,
                        ),
                        label: Text(w < 385 ? 'PWA' : 'Встановити'),
                        onPressed: () {
                          if (installLuna()) return;
                          showDialog<void>(
                            context: context,
                            builder: (ctx) => LunaDialog(
                              title: const Text('Luna на пристрої'),
                              content: const Text(
                                'Браузер зараз не пропонує встановлення. Перевір меню браузера або значок встановлення в адресному рядку. На телефоні пошукай «Додати на головний екран». Збережені пісні доступні й у браузері.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('Зрозуміло'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
                SizedBox(height: w < 650 ? 18 : 30),
                if (kIsWeb) ...[
                  Material(
                    color: context.night
                        ? LunaPalette.syncBannerDark
                        : LunaPalette.syncBannerLight,
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: context.sea,
                        foregroundColor: context.night ? ink : LunaPalette.white,
                        child: Icon(Icons.cloud_outlined),
                      ),
                      title: Text(
                        vault.uid.isEmpty
                            ? 'Гостьовий режим'
                            : libraryData.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                        ),
                      ),
                      subtitle: Text(
                        vault.uid.isEmpty
                            ? 'Увійти для синхронізації'
                            : 'Профіль · Очікують ${libraryData.pending}',
                        style: TextStyle(color: context.sea),
                      ),
                      trailing: Icon(Icons.arrow_forward, color: context.sea),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const CloudPage()),
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),
                ],
                Row(
                  children: [
                    Icon(Icons.graphic_eq, color: context.soft, size: 20),
                    const SizedBox(width: 10),
                    const Text(
                      'Музична студія',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Обери простір, з якого хочеш почати.',
                  style: TextStyle(color: context.soft),
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (_, box) {
                    final narrow = box.maxWidth < 690;
                    final cardWidth = narrow ? box.maxWidth : (box.maxWidth - 28) / 3;
                    Widget destination({
                      required IconData icon,
                      required String title,
                      required String subtitle,
                      required VoidCallback onTap,
                      Widget? trailing,
                      double iconSize = 24,
                    }) => SizedBox(
                      width: cardWidth,
                      child: Material(
                        color: context.paper,
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: onTap,
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(icon, color: context.violet, size: iconSize),
                                    const Spacer(),
                                    if (trailing != null) trailing,
                                    const SizedBox(width: 8),
                                    Icon(Icons.north_east, size: 16, color: context.soft),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 6),
                                Text(subtitle, style: TextStyle(color: context.soft, fontSize: 13)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                    return Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      children: [
                        destination(
                          icon: Icons.music_note_outlined,
                          iconSize: 20,
                          title: 'Остання пісня',
                          subtitle: recentTrack?.song.title ?? 'Ще немає композицій',
                          trailing: recentTrack == null ? null : amount('music'),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => recentTrack == null
                                  ? const Studio(openFilesOnStart: true)
                                  : Studio(initialTrackId: recentTrack.id),
                            ),
                          ),
                        ),
                        destination(
                          icon: Icons.folder_open_outlined,
                          title: 'Файли',
                          subtitle: 'Папки, композиції, імпорт і кошик',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const Studio(openFilesOnStart: true),
                            ),
                          ),
                        ),
                        destination(
                          icon: Icons.piano,
                          title: 'Інструменти',
                          subtitle: 'Музична студія та робота зі звуком',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const InstrumentsPage()),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 28),
                Row(
                  children: [
                    Icon(Icons.auto_stories_outlined, color: context.soft, size: 20),
                    const SizedBox(width: 10),
                    const Text('Блокноти', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (_, box) {
                    final narrow = box.maxWidth < 690;
                    return Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      children: [
                        for (final e in sections.entries)
                          SizedBox(
                            width: narrow
                                ? box.maxWidth
                                : (box.maxWidth - 28) / 3,
                            child: Material(
                              color: context.paper,
                              borderRadius: BorderRadius.circular(18),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => open(e.key),
                                child: Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            e.value.$2,
                                            color: context.night
                                                ? e.value.$4
                                                : context.violet,
                                          ),
                                          const SizedBox(width: 12),
                                          Text(
                                            e.value.$1,
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const Spacer(),
                                          amount(e.key),
                                          const SizedBox(width: 8),
                                          Icon(
                                            Icons.north_east,
                                            size: 16,
                                            color: context.soft,
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: narrow ? 6 : 26),
                                      Text(
                                        e.value.$3,
                                        style: TextStyle(color: context.soft),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 28),
                Align(
                  alignment: Alignment.center,
                  child: Text(
                    'Luna Studio · v$lunaVersion · code $lunaVersionCode · build #$lunaBuild',
                    style: TextStyle(
                      color: context.soft,
                      fontSize: 11,
                      letterSpacing: .2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Notebook extends StatefulWidget {
  final String id;
  const Notebook(this.id, {super.key});
  @override
  State<Notebook> createState() => _NotebookState();
}

class _NotebookState extends State<Notebook> {
  String get storage => widget.id;
  final entries = <String>[];
  bool ready = false, failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final raw = libraryData.notes[storage];
      if (raw != null) entries.addAll(raw);
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => ready = true);
  }

  Future<void> edit(int i) async {
    final original = i < 0 ? '' : entries[i];
    var draft = original;
    var saving = false;
    final result = await showDialog<List<String>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => PopScope(
          canPop: !saving,
          child: LunaDialog(
            title: Text(i < 0 ? 'Новий запис' : 'Редагувати запис'),
            content: SizedBox(
              width: 520,
              child: TextFormField(
                initialValue: original,
                enabled: !saving,
                autofocus: true,
                minLines: 3,
                maxLines: 10,
                onChanged: (v) => update(() => draft = v),
                decoration: const InputDecoration(
                  hintText: 'Назва в першому рядку…',
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Скасувати'),
              ),
              FilledButton(
                onPressed: saving || draft.trim().isEmpty
                    ? null
                    : () async {
                        final copy = [...entries];
                        if (i >= 0) copy.removeAt(i);
                        copy.insert(0, draft.trim());
                        update(() => saving = true);
                        try {
                          libraryData.notes[storage] = copy;
                          await commit();
                          if (ctx.mounted) Navigator.pop(ctx, copy);
                        } catch (_) {
                          if (ctx.mounted) {
                            update(() => saving = false);
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text('Не вдалося зберегти запис'),
                              ),
                            );
                          }
                        }
                      },
                child: const Text('Зберегти'),
              ),
            ],
          ),
        ),
      ),
    );
    if (result != null && mounted)
      setState(() {
        entries
          ..clear()
          ..addAll(result);
      });
  }

  @override
  Widget build(BuildContext context) {
    final section = sections[widget.id]!;
    return Scaffold(
      appBar: AppBar(title: Text(section.$1), actions: const [ThemeButton()]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Text(
                section.$3,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              if (!ready)
                const LinearProgressIndicator()
              else if (failed)
                const Text('Не вдалося прочитати записи')
              else ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: () => edit(-1),
                    icon: const Icon(Icons.add),
                    label: const Text('Новий запис'),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Записи зберігаються тут окремо від музичних копій.',
                    style: TextStyle(color: context.soft),
                  ),
                ),
                for (int i = 0; i < entries.length; i++)
                  Card(
                    child: ListTile(
                      onTap: () => edit(i),
                      leading: Icon(
                        section.$2,
                        color: context.night ? section.$4 : context.violet,
                      ),
                      title: Text(entries[i].split('\n').first),
                      subtitle: Text(
                        entries[i].split('\n').skip(1).join('\n'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.edit_outlined),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}


class InstrumentsPage extends StatelessWidget {
  const InstrumentsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Інструменти')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.graphic_eq),
              title: const Text('Музична студія'),
              subtitle: const Text('Інструменти для створення та роботи зі звуком'),
              initiallyExpanded: true,
              children: [
                ListTile(
                  leading: const Icon(Icons.view_timeline_outlined),
                  title: const Text('Backing Track Studio'),
                  subtitle: const Text('Таймлайн, аранжування й бекінги'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const MusicWorkspacePage()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
