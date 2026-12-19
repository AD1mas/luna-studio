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
    required this.scale,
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
  final MusicalScale scale;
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
              spacing: 8,
              runSpacing: 4,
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
                const Text('Гама:', style: TextStyle(fontSize: 11)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Container(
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
                      ScaleDefinition.labels[scale]!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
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
