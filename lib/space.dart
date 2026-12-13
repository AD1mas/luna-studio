import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'art.dart';
import 'cloud.dart';
import 'offline.dart';
import 'install.dart' if (dart.library.js_interop) 'install_web.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'book.dart';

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
    final raw = await SharedPreferencesAsync().getString(
      key == 'music' ? 'luna1' : 'notebook.$key',
    );
    if (key == 'music') return deviceSongs(raw).length;
    return raw == null ? 0 : (jsonDecode(raw) as List).length;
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
        style: const TextStyle(color: muted, fontSize: 15),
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
                    Icon(Icons.nights_stay_rounded, color: accent, size: 32),
                    SizedBox(width: 10),
                    Text(
                      'Luna',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Spacer(),
                    if (kIsWeb)
                      TextButton.icon(
                        icon: const Icon(Icons.install_mobile_outlined),
                        label: const Text('Встановити'),
                        onPressed: () {
                          if (installLuna()) return;
                          showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Luna на пристрої'),
                              content: const Text(
                                'Браузер зараз не пропонує встановлення. Відкрий Luna у звичайній вкладці Chrome та перевір меню ⋮ → «Встановити застосунок» або «Додати на головний екран». Якщо є лише ярлик, користуйся вебверсією. Офлайн-бібліотека працює й у браузері.',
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
                    color: const Color(0xff192e30),
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      leading: const CircleAvatar(
                        backgroundColor: mint,
                        foregroundColor: ink,
                        child: Icon(Icons.cloud_outlined),
                      ),
                      title: const Text(
                        'Моя хмара',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                        ),
                      ),
                      subtitle: const Text(
                        'Вхід і пісні з усіх пристроїв',
                        style: TextStyle(color: mint),
                      ),
                      trailing: const Icon(Icons.arrow_forward, color: mint),
                      onTap: () async {
                        final copy = await Navigator.push<List<Song>>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const CloudPage(null),
                          ),
                        );
                        if (context.mounted && copy != null)
                          Navigator.pushNamed(
                            context,
                            '/music',
                            arguments: copy,
                          );
                      },
                    ),
                  ),
                  const OfflineLink(),
                  const SizedBox(height: 18),
                ],
                const Row(
                  children: [
                    Icon(Icons.devices_outlined, color: muted, size: 20),
                    SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'На цьому пристрої',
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
                              color: panel,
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
                                          Icon(e.value.$2, color: e.value.$4),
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
                                          const Icon(
                                            Icons.north_east,
                                            size: 16,
                                            color: muted,
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: narrow ? 6 : 26),
                                      Text(
                                        e.value.$3,
                                        style: const TextStyle(color: muted),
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
  final db = SharedPreferencesAsync();
  String get storage => 'notebook.${widget.id}';
  final entries = <String>[];
  bool ready = false, failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final raw = await db.getString(storage);
      if (raw != null) entries.addAll(List<String>.from(jsonDecode(raw)));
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
          child: AlertDialog(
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
                          await db.setString(storage, jsonEncode(copy));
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
      appBar: AppBar(title: Text(section.$1)),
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
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Записи зберігаються тут окремо від музичних копій.',
                    style: TextStyle(color: muted),
                  ),
                ),
                for (int i = 0; i < entries.length; i++)
                  Card(
                    child: ListTile(
                      onTap: () => edit(i),
                      leading: Icon(section.$2, color: section.$4),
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
