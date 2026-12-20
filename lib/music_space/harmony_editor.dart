import 'package:material_ui/material_ui.dart';

class HarmonyEditor extends StatelessWidget {
  const HarmonyEditor({
    super.key,
    required this.progression,
    required this.chordsConfirmed,
    required this.chordsEverConfirmed,
    required this.hasGeneratedHarmony,
    required this.chordTokens,
    required this.selectedChordIndex,
    required this.onChanged,
    required this.onSelectChord,
    required this.onDeleteChord,
    required this.onAddChord,
    required this.onMoveChord,
    required this.onEditChord,
    required this.onConfirm,
    required this.onGenerate,
    required this.error,
  });

  final TextEditingController progression;
  final bool chordsConfirmed;
  final bool chordsEverConfirmed;
  final bool hasGeneratedHarmony;
  final List<String> chordTokens;
  final int selectedChordIndex;
  final ValueChanged<String> onChanged;
  final ValueChanged<int> onSelectChord;
  final ValueChanged<int> onDeleteChord;
  final VoidCallback onAddChord;
  final ValueChanged<int> onMoveChord;
  final VoidCallback onEditChord;
  final VoidCallback onConfirm;
  final VoidCallback onGenerate;
  final String? error;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              const Icon(Icons.music_note),
              Text('Гармонія', style: Theme.of(context).textTheme.titleLarge),
              Chip(
                avatar: Icon(
                  chordsConfirmed ? Icons.check_circle : Icons.error_outline,
                  size: 16,
                ),
                label: Text(
                  chordsConfirmed
                      ? 'Підтверджено'
                      : chordsEverConfirmed || hasGeneratedHarmony
                      ? 'Не підтверджено'
                      : 'Не обрано',
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Збери послідовність. Кожен акорд можна вибрати, змінити або переставити.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: progression,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Акорди',
              hintText: 'Am F C G',
              border: OutlineInputBorder(),
              helperText: 'Розділяй акорди пробілами',
            ),
            onChanged: onChanged,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (var index = 0; index < chordTokens.length; index++)
                InputChip(
                  label: Text(chordTokens[index]),
                  selected: selectedChordIndex == index,
                  onPressed: () => onSelectChord(index),
                  onDeleted: () => onDeleteChord(index),
                ),
              ActionChip(
                avatar: const Icon(Icons.add),
                label: const Text('Додати акорд'),
                onPressed: onAddChord,
              ),
            ],
          ),
          if (chordTokens.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Обрано: ${chordTokens[selectedChordIndex.clamp(0, chordTokens.length - 1).toInt()]}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Пересунути ліворуч',
                  visualDensity: VisualDensity.compact,
                  onPressed: selectedChordIndex == 0
                      ? null
                      : () => onMoveChord(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Пересунути праворуч',
                  visualDensity: VisualDensity.compact,
                  onPressed: selectedChordIndex >= chordTokens.length - 1
                      ? null
                      : () => onMoveChord(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                TextButton.icon(
                  onPressed: onEditChord,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Змінити'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onGenerate,
                icon: const Icon(Icons.casino_outlined),
                label: const Text('Згенерувати акорди'),
              ),
              OutlinedButton.icon(
                onPressed: onConfirm,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Підтвердити акорди'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
