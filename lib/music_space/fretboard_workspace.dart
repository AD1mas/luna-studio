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
    this.initiallyExpanded = false,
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
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      leading: const Icon(Icons.piano),
      title: const Text('Гітарний гриф'),
      subtitle: const Text('Прослуховування нот і візуалізація аплікатур'),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            IconButton(
              tooltip: 'Зменшити гриф',
              onPressed: canZoomOut ? onZoomOut : null,
              icon: const Icon(Icons.remove),
            ),
            Text('${(fretboardZoom * 100).round()}%'),
            IconButton(
              tooltip: 'Збільшити гриф',
              onPressed: canZoomIn ? onZoomIn : null,
              icon: const Icon(Icons.add),
            ),
            IconButton(
              tooltip: 'Розгорнути гриф',
              onPressed: onFullscreen,
              icon: const Icon(Icons.open_in_full),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (chordTokens.isNotEmpty)
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<int>(
                  initialValue: selectedChordIndex
                      .clamp(0, chordTokens.length - 1)
                      .toInt(),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Акорд на грифі',
                  ),
                  items: [
                    for (var index = 0; index < chordTokens.length; index++)
                      DropdownMenuItem(
                        value: index,
                        child: Text(chordTokens[index]),
                      ),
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
        const SizedBox(height: 10),
        Listener(
          onPointerSignal: (signal) {
            if (signal is PointerScrollEvent && scrollController.hasClients) {
              final delta = signal.scrollDelta.dy != 0
                  ? signal.scrollDelta.dy
                  : signal.scrollDelta.dx;
              final position = scrollController.position;
              scrollController.jumpTo(
                (position.pixels + delta)
                    .clamp(0.0, position.maxScrollExtent)
                    .toDouble(),
              );
            }
          },
          child: fretboard,
        ),
        const SizedBox(height: 6),
        Text(
          'Торкнися ноти, щоб почути її. Гриф можна прокручувати горизонтально.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}
