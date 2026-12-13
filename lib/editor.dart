import 'package:flutter/material.dart';
import 'book.dart';
import 'music.dart';

class Editor extends StatefulWidget {
  final Song song;
  const Editor(this.song, {super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final title = TextEditingController(text: widget.song.title),
      body = TextEditingController(text: widget.song.body),
      memo = TextEditingController(text: widget.song.memo);
  final key = GlobalKey<FormState>();
  @override
  void dispose() {
    title.dispose();
    body.dispose();
    memo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Редактор'),
      actions: [
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate())
              Navigator.pop(
                context,
                Song(
                  title.text.trim(),
                  body.text,
                  memo.text,
                  shift: widget.song.shift,
                  bpm: widget.song.bpm,
                ),
              );
          },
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
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextFormField(
                controller: title,
                validator: (s) => s!.trim().isEmpty ? 'Додай назву' : null,
                decoration: const InputDecoration(labelText: 'Назва пісні'),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: body,
                minLines: 10,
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
  );
}
