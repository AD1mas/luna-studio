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
  final bool showScaleOnly;
  final bool showChordShape;
  final ValueChanged<bool> onScaleChanged;
  final ValueChanged<bool> onChordShapeChanged;
  final ScrollController scrollController;
  final Widget fretboard;
  final bool settingsExpanded;
  final ValueChanged<bool> onSettingsChanged;
  final String scaleLabel;
  final ValueChanged<Offset> onDragUpdate;

  Widget _settings(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => onSettingsChanged(!settingsExpanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.tune, size: 17),
              const SizedBox(width: 7),
              const Expanded(child: Text('Налаштування',
                style: TextStyle(fontWeight: FontWeight.w700))),
              Icon(settingsExpanded ? Icons.expand_less : Icons.expand_more),
            ],
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: settingsExpanded
            ? Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Chip(
                      avatar: const Icon(Icons.music_note, size: 16),
                      label: Text(scaleLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                      visualDensity: VisualDensity.compact,
                    ),
                    if (chordTokens.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int>(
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
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        FilterChip(label: const Text('Гама'),
                          selected: showScaleOnly && !showChordShape,
                          onSelected: onScaleChanged),
                        FilterChip(label: const Text('Аплікатура'),
                          selected: showChordShape,
                          onSelected: onChordShapeChanged),
                      ],
                    ),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Text('Гама: $scaleLabel',
                  style: Theme.of(context).textTheme.labelSmall,
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
      ),
    ],
  );

  Widget _fretboardPane(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => onDragUpdate(details.delta),
        child: Row(
          children: [
            const Icon(Icons.drag_indicator, size: 20),
            const SizedBox(width: 5),
            const Icon(Icons.piano, size: 19),
            const SizedBox(width: 7),
            const Expanded(
              child: Text('Гітарний гриф', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const Text('Перетягни', style: TextStyle(fontSize: 11)),
          ],
        ),
      ),
      Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 0,
        children: [
          IconButton(
            tooltip: 'Зменшити гриф',
            visualDensity: VisualDensity.compact,
            onPressed: canZoomOut ? onZoomOut : null,
            icon: const Icon(Icons.remove),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Text('${(fretboardZoom * 100).round()}%',
              style: Theme.of(context).textTheme.labelSmall),
          ),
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
      const SizedBox(height: 5),
      Listener(
        onPointerSignal: (signal) {
          if (signal is PointerScrollEvent && scrollController.hasClients) {
            final delta = signal.scrollDelta.dy != 0
                ? signal.scrollDelta.dy
                : signal.scrollDelta.dx;
            final position = scrollController.position;
            scrollController.jumpTo(
              (position.pixels + delta).clamp(0.0, position.maxScrollExtent).toDouble(),
            );
          }
        },
        child: RepaintBoundary(child: fretboard),
      ),
      const SizedBox(height: 3),
      Text(
        'Торкнися ноти, щоб почути її · горизонтальна прокрутка для решти ладів',
        style: Theme.of(context).textTheme.bodySmall,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sideBySide = constraints.maxWidth >= 900;
          if (!sideBySide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _fretboardPane(context),
                _settings(context),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: _fretboardPane(context)),
              const SizedBox(width: 12),
              SizedBox(width: 250, child: _settings(context)),
            ],
          );
        },
      ),
    ),
  );
}
