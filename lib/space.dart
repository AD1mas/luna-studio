import 'appearance.dart';
import 'package:flutter/material.dart';

import 'art.dart';
import 'cloud.dart';
import 'library.dart';
import 'install.dart' if (dart.library.js_interop) 'install_web.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

const lunaVersion = String.fromEnvironment('LUNA_VERSION', defaultValue: '0.4.0');
const lunaVersionCode = String.fromEnvironment('LUNA_VERSION_CODE', defaultValue: '40');
const lunaBuild = String.fromEnvironment('LUNA_BUILD', defaultValue: '—');

const sections = {
  'stories': (
    'Тексти',
    Icons.auto_stories_outlined,
    'Оповідання та вірші',
    Color(0xffffc0a3),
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
                        ? const Color(0xff192e30)
                        : const Color(0xffdaf1ec),
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: context.sea,
                        foregroundColor: context.night ? ink : Colors.white,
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
                    Icon(Icons.devices_outlined, color: context.soft, size: 20),
                    SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Творчий простір',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: CustomPaint(
                    painter: Dusk(0),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => open('music'),
                        child: Padding(
                          padding: EdgeInsets.all(w < 650 ? 20 : 34),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.graphic_eq, color: accent),
                                  const SizedBox(width: 10),
                                  const Text(
                                    'ПІСЕННИК   /   ',
                                    style: TextStyle(
                                      letterSpacing: 1.6,
                                      color: accent,
                                    ),
                                  ),
                                  amount('music'),
                                ],
                              ),
                              const SizedBox(height: 22),
                              Text(
                                'Музична студія',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: w < 650 ? 23 : 32,
                                  fontWeight: FontWeight.bold,
                                  shadows: const [
                                    Shadow(color: ink, blurRadius: 8),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Пісні, акорди й гітарний гриф',
                                style: TextStyle(
                                  color: Colors.white,
                                  shadows: [Shadow(color: ink, blurRadius: 6)],
                                ),
                              ),
                              const SizedBox(height: 24),
                              FilledButton.icon(
                                onPressed: () => open('music'),
                                icon: const Icon(Icons.arrow_forward),
                                label: const Text('Відкрити студію'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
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
                    'Luna Studio · v$lunaVersion · code $lunaVersionCode · build $lunaBuild',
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
