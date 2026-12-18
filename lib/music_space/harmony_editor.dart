import 'package:material_ui/material_ui.dart';

class HarmonyEditor extends StatelessWidget {
  const HarmonyEditor({
    super.key,
    required this.progression,
    required this.chordsConfirmed,
    required this.chordTokens,
    required this.selectedChordIndex,
    required this.onChanged,
    required this.onSelectChord,
    required this.onDeleteChord,
    required this.onAddChord,
    required this.onMoveChord,
    required this.onEditChord,
    required this.onConfirm,
    required this.error,
    required this.detectedKeyLabel,
  });

  final TextEditingController progression;
  final bool chordsConfirmed;
  final List<String> chordTokens;
  final int selectedChordIndex;
  final ValueChanged<String> onChanged;
  final ValueChanged<int> onSelectChord;
  final ValueChanged<int> onDeleteChord;
  final VoidCallback onAddChord;
  final ValueChanged<int> onMoveChord;
  final VoidCallback onEditChord;
  final VoidCallback onConfirm;
  final String? error;
  final String? detectedKeyLabel;

  @override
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
                  widget.chordsConfirmed ? Icons.check_circle : Icons.edit,
                  size: 16,
                ),
                label: Text(widget.chordsConfirmed ? 'Підтверджено' : 'Чернетка'),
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
            controller: widget.progression,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Акорди',
              hintText: 'Am F C G',
              border: OutlineInputBorder(),
              helperText: 'Розділяй акорди пробілами',
            ),
            onChanged: widget.onChanged,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (var index = 0; index < widget.chordTokens.length; index++)
                InputChip(
                  label: Text(widget.chordTokens[index]),
                  selected: widget.selectedChordIndex == index,
                  onPressed: () => widget.onSelectChord(index),
                  onDeleted: () => widget.onDeleteChord(index),
                ),
              ActionChip(
                avatar: const Icon(Icons.add),
                label: const Text('Додати акорд'),
                onPressed: widget.onAddChord,
              ),
            ],
          ),
          if (widget.chordTokens.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Обрано: ${widget.chordTokens[widget.selectedChordIndex.clamp(0, widget.chordTokens.length - 1).toInt()]}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Пересунути ліворуч',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.selectedChordIndex == 0
                      ? null
                      : () => widget.onMoveChord(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Пересунути праворуч',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.selectedChordIndex >= widget.chordTokens.length - 1
                      ? null
                      : () => widget.onMoveChord(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                TextButton.icon(
                  onPressed: widget.onEditChord,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Змінити'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (widget.error != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.widget.error),
            ),
          ],
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: widget.onConfirm,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Підтвердити акорди'),
              ),
              if (widget.detectedKeyLabel != null && widget.chordsConfirmed)
                SizedBox(
                  width: 220,
                  child: Text(
                    widget.detectedKeyLabel!,
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
