import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

class FretboardWorkspace extends StatelessWidget {
  const FretboardWorkspace({
    super.key,
    required this.chordTokens,
    required this.selectedChordIndex,
    required this.fretboardZoom,
    required this.canZoomOut,
    required this.canZoomIn,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onFullscreen,
    required this.onChordChanged,
    required this.showScaleOnly,
    required this.showChordShape,
    required this.onScaleChanged,
    required this.onChordShapeChanged,
    required this.scrollController,
    required this.fretboard,
    required this.settingsExpanded,
    required this.onSettingsChanged,
    required this.scaleLabel,
  });

  final List<String> chordTokens;
  final int selectedChordIndex;
  final double fretboardZoom;
  final bool canZoomOut;
  final bool canZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onFullscreen;
  final ValueChanged<int> onChordChanged;
  final bool showScaleOnly;
  final bool showChordShape;
  final ValueChanged<bool> onScaleChanged;
  final ValueChanged<bool> onChordShapeChanged;
  final ScrollController scrollController;
  final Widget fretboard;
  final bool settingsExpanded;
  final ValueChanged<bool> onSettingsChanged;
  final String scaleLabel;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.piano),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Гітарний гриф', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: settingsExpanded ? 'Приховати налаштування грифа' : 'Налаштування грифа',
                visualDensity: VisualDensity.compact,
                onPressed: () => onSettingsChanged(!settingsExpanded),
                icon: Icon(settingsExpanded ? Icons.tune : Icons.tune_outlined),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            children: [
              IconButton(
                tooltip: 'Зменшити гриф',
                visualDensity: VisualDensity.compact,
                onPressed: canZoomOut ? onZoomOut : null,
                icon: const Icon(Icons.remove),
              ),
              Text('${(fretboardZoom * 100).round()}%'),
              IconButton(
                tooltip: 'Збільшити гриф',
                visualDensity: VisualDensity.compact,
                onPressed: canZoomIn ? onZoomIn : null,
                icon: const Icon(Icons.add),
              ),
              IconButton(
                tooltip: 'Відкрити гриф на весь екран',
                visualDensity: VisualDensity.compact,
                onPressed: onFullscreen,
                icon: const Icon(Icons.open_in_full),
              ),
            ],
          ),
          if (settingsExpanded) ...[
            const Divider(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: const Icon(Icons.music_note, size: 16),
                  label: Text(scaleLabel),
                ),
                if (chordTokens.isNotEmpty)
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<int>(
                      initialValue: selectedChordIndex.clamp(0, chordTokens.length - 1).toInt(),
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Акорд на грифі', isDense: true),
                      items: [
                        for (var index = 0; index < chordTokens.length; index++)
                          DropdownMenuItem(value: index, child: Text(chordTokens[index])),
                      ],
                      onChanged: (value) {
                        if (value != null) onChordChanged(value);
                      },
                    ),
                  ),
                FilterChip(
                  label: const Text('Гама'),
                  selected: showScaleOnly && !showChordShape,
                  onSelected: onScaleChanged,
                ),
                FilterChip(
                  label: const Text('Аплікатура'),
                  selected: showChordShape,
                  onSelected: onChordShapeChanged,
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Listener(
            onPointerSignal: (signal) {
              if (signal is PointerScrollEvent && scrollController.hasClients) {
                final delta = signal.scrollDelta.dy != 0 ? signal.scrollDelta.dy : signal.scrollDelta.dx;
                final position = scrollController.position;
                scrollController.jumpTo((position.pixels + delta).clamp(0.0, position.maxScrollExtent).toDouble());
              }
            },
            child: fretboard,
          ),
          const SizedBox(height: 4),
          Text('Торкнися ноти, щоб почути її. Гриф прокручується горизонтально.',
            style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );
}
