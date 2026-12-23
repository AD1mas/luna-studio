import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import '../music/music.dart';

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
    required this.soundEnabled,
    required this.onSoundChanged,
    required this.onFullscreen,
    required this.onChordChanged,
    required this.scrollController,
    required this.fretboard,
    required this.keyLabel,
    required this.root,
    required this.onRootChanged,
    required this.scale,
    required this.onScaleChanged,
    required this.showScaleOnly,
    required this.onShowScaleOnlyChanged,
    required this.showChordShape,
    required this.onShowChordShapeChanged,
    required this.onDragUpdate,
  });

  final List<String> chordTokens;
  final int selectedChordIndex;
  final double fretboardZoom;
  final bool canZoomOut;
  final bool canZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final bool soundEnabled;
  final ValueChanged<bool> onSoundChanged;
  final VoidCallback onFullscreen;
  final ValueChanged<int> onChordChanged;
  final ScrollController scrollController;
  final Widget fretboard;
  final String keyLabel;
  final int root;
  final ValueChanged<int> onRootChanged;
  final MusicalScale scale;
  final ValueChanged<MusicalScale> onScaleChanged;
  final bool showScaleOnly;
  final ValueChanged<bool> onShowScaleOnlyChanged;
  final bool showChordShape;
  final ValueChanged<bool> onShowChordShapeChanged;
  final ValueChanged<Offset> onDragUpdate;

  Widget _compactIconButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
  }) => IconButton(
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 30, height: 32),
    onPressed: onPressed,
    icon: Icon(icon, size: 18),
  );

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 3, 6, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) => onDragUpdate(details.delta),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 2, vertical: 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.drag_indicator, size: 18),
                        SizedBox(width: 2),
                        Text(
                          'Гриф',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                _compactIconButton(
                  tooltip: 'Зменшити гриф',
                  icon: Icons.remove,
                  onPressed: canZoomOut ? onZoomOut : null,
                ),
                SizedBox(
                  width: 32,
                  child: Text(
                    '${(fretboardZoom * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                _compactIconButton(
                  tooltip: 'Збільшити гриф',
                  icon: Icons.add,
                  onPressed: canZoomIn ? onZoomIn : null,
                ),
                _compactIconButton(
                  tooltip: soundEnabled ? 'Вимкнути звук грифа' : 'Увімкнути звук грифа',
                  icon: soundEnabled ? Icons.volume_up : Icons.volume_off,
                  onPressed: () => onSoundChanged(!soundEnabled),
                ),
                _compactIconButton(
                  tooltip: 'Відкрити гриф на весь екран',
                  icon: Icons.open_in_full,
                  onPressed: onFullscreen,
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Тональність:', style: TextStyle(fontSize: 11)),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    keyLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                DropdownButton<int>(
                  key: const ValueKey('fretboard-root-selector'),
                  value: root,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: List.generate(
                    12,
                    (index) => DropdownMenuItem(
                      value: index,
                      child: Text(notes[index]),
                    ),
                  ),
                  onChanged: (value) {
                    if (value != null) onRootChanged(value);
                  },
                ),
                const Text('Гама:', style: TextStyle(fontSize: 11)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: DropdownButton<MusicalScale>(
                    key: const ValueKey('fretboard-scale-selector'),
                    value: scale,
                    isDense: true,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: MusicalScale.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(
                              ScaleDefinition.labels[value]!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) onScaleChanged(value);
                    },
                  ),
                ),
                FilterChip(
                  label: const Text('Ноти гами'),
                  visualDensity: VisualDensity.compact,
                  selected: showScaleOnly && !showChordShape,
                  onSelected: onShowScaleOnlyChanged,
                ),
                FilterChip(
                  label: const Text('Форма акорду'),
                  visualDensity: VisualDensity.compact,
                  selected: showChordShape,
                  onSelected: onShowChordShapeChanged,
                ),
              ],
            ),
            Listener(
              onPointerSignal: (signal) {
                if (signal is PointerScrollEvent &&
                    scrollController.hasClients) {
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
              child: RepaintBoundary(child: fretboard),
            ),
          ],
        ),
      ),
    );
  }
}
