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
    required this.onFullscreen,
    required this.onChordChanged,
    required this.scrollController,
    required this.fretboard,
    required this.keyLabel,
    required this.scale,
    required this.onScaleChanged,
    required this.onDragUpdate,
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
  final ScrollController scrollController;
  final Widget fretboard;
  final String keyLabel;
  final MusicalScale scale;
  final ValueChanged<MusicalScale> onScaleChanged;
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
    final selectedIndex = chordTokens.isEmpty
        ? 0
        : selectedChordIndex.clamp(0, chordTokens.length - 1).toInt();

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
                        Text('Гриф', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                SizedBox(
                  width: 78,
                  child: chordTokens.isEmpty
                      ? const Text('Акорд —', maxLines: 1, overflow: TextOverflow.ellipsis)
                      : DropdownButton<int>(
                          value: selectedIndex,
                          isExpanded: true,
                          isDense: true,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (var index = 0; index < chordTokens.length; index++)
                              DropdownMenuItem(
                                value: index,
                                child: Text(chordTokens[index], maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) onChordChanged(value);
                          },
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
                  tooltip: 'Відкрити гриф на весь екран',
                  icon: Icons.open_in_full,
                  onPressed: onFullscreen,
                ),
              ],
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    keyLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                const SizedBox(width: 8),
                const Text('Гама', style: TextStyle(fontSize: 11)),
                const SizedBox(width: 4),
                Expanded(
                  child: DropdownButton<MusicalScale>(
                    value: scale,
                    isExpanded: true,
                    isDense: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final item in MusicalScale.values)
                        DropdownMenuItem(
                          value: item,
                          child: Text(
                            ScaleDefinition.labels[item]!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) onScaleChanged(value);
                    },
                  ),
                ),
              ],
            ),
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
              child: RepaintBoundary(child: fretboard),
            ),
          ],
        ),
      ),
    );
  }
}
