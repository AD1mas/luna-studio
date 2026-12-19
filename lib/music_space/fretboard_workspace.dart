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
    required this.scrollController,
    required this.fretboard,
    required this.scaleLabel,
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
  final String scaleLabel;
  final ValueChanged<Offset> onDragUpdate;

  Widget _header(BuildContext context) {
    final selectedIndex = chordTokens.isEmpty
        ? 0
        : selectedChordIndex.clamp(0, chordTokens.length - 1).toInt();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) => onDragUpdate(details.delta),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 7, horizontal: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.drag_indicator, size: 19),
                    SizedBox(width: 3),
                    Text('Гітарний гриф', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: chordTokens.isEmpty
                  ? const Text('Акорд не задано', maxLines: 1,
                      overflow: TextOverflow.ellipsis)
                  : DropdownButton<int>(
                      value: selectedIndex,
                      isExpanded: true,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      hint: const Text('Акорд'),
                      items: [
                        for (var index = 0; index < chordTokens.length; index++)
                          DropdownMenuItem(
                            value: index,
                            child: Text(chordTokens[index],
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) onChordChanged(value);
                      },
                    ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 132),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  scaleLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Відкрити гриф на весь екран',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              onPressed: onFullscreen,
              icon: const Icon(Icons.open_in_full, size: 19),
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Зменшити гриф',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 36, height: 34),
              onPressed: canZoomOut ? onZoomOut : null,
              icon: const Icon(Icons.remove, size: 19),
            ),
            SizedBox(
              width: 42,
              child: Text(
                '${(fretboardZoom * 100).round()}%',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
            IconButton(
              tooltip: 'Збільшити гриф',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 36, height: 34),
              onPressed: canZoomIn ? onZoomIn : null,
              icon: const Icon(Icons.add, size: 19),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(9, 5, 9, 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(context),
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
