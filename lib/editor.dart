import 'appearance.dart';
import 'art.dart';
import 'package:flutter/material.dart';
import 'book.dart';
import 'library.dart';
import 'dart:async';
import 'music.dart';

class Editor extends StatefulWidget {
  final Song song;
  final String id, status;
  const Editor(this.song, this.id, this.status, {super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final title = TextEditingController(text: widget.song.title),
      body = TextEditingController(text: widget.song.body),
      memo = TextEditingController(text: widget.song.memo);
  final key = GlobalKey<FormState>();
  Timer? timer;
  bool dirty = false, failed = false, leaving = false;
  Song get value => Song(
    title.text,
    body.text,
    memo.text,
    shift: widget.song.shift,
    bpm: widget.song.bpm,
  );
  void change() {
    if (!dirty) setState(() => dirty = true);
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), draft);
  }

  Future<bool> draft() async {
    libraryData.drafts[widget.id] = value;
    try {
      await commit();
      return true;
    } catch (_) {
      if (mounted) setState(() => failed = true);
      return false;
    }
  }

  Future<void> leave(bool save) async {
    if (leaving) return;
    if (save && !key.currentState!.validate()) return;
    leaving = true;
    if (!save && dirty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => LunaDialog(
          title: const Text('Залишити чернетку?'),
          content: const Text(
            'Текст залишиться на пристрої до наступного відкриття.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Назад'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Відхилити'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Залишити'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (ok == null) {
        leaving = false;
        return;
      }
      timer?.cancel();
      if (ok) {
        if (!await draft()) {
          leaving = false;
          return;
        }
      } else {
        libraryData.drafts.remove(widget.id);
        try {
          await commit();
        } catch (_) {
          if (mounted) setState(() => failed = true);
          leaving = false;
          return;
        }
      }
    }
    timer?.cancel();
    if (save && !await draft()) {
      leaving = false;
      return;
    }
    if (mounted)
      Navigator.pop(context, save ? (value..title = title.text.trim()) : null);
  }

  @override
  void dispose() {
    timer?.cancel();
    title.dispose();
    body.dispose();
    memo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) leave(false);
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text(
          'Редактор',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(44, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: () => leave(true),
            child: const Text('Зберегти'),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Form(
            key: key,
            onChanged: change,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  failed
                      ? 'Не вдалося зберегти. Скопіюй текст перед виходом.'
                      : dirty
                      ? 'Чернетка · лише на пристрої'
                      : widget.status,
                  style: TextStyle(
                    color: failed ? context.colors.error : context.soft,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: title,
                  validator: (s) => s!.trim().isEmpty ? 'Додай назву' : null,
                  decoration: const InputDecoration(labelText: 'Назва пісні'),
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: body,
                  minLines: MediaQuery.sizeOf(context).height < 700 ? 5 : 9,
                  maxLines: null,
                  validator: (s) {
                    if (s!.replaceAll(token, '').contains(RegExp(r'[\[\]]')))
                      return 'Перевір квадратні дужки';
                    for (final m in token.allMatches(s)) {
                      if (Chord.parse(m[1]!) == null)
                        return 'Невідомий акорд [${m[1]}]';
                    }
                    return null;
                  },
                  decoration: const InputDecoration(
                    labelText: 'Текст і акорди в початковій тональності',
                    alignLabelWithHint: true,
                    hintText: '# Куплет\n[Em]Перший рядок [D]пісні',
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Постав [Am] перед потрібним складом. Для назви частини почни рядок із # та пробілу.\nАкорди від A до G, # або b, з m, 7, m7, maj7, sus2, sus4 чи 5.',
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: memo,
                  minLines: 2,
                  maxLines: null,
                  decoration: const InputDecoration(labelText: 'Де зупинився?'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
