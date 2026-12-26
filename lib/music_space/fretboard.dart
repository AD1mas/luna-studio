import 'package:material_ui/material_ui.dart';
import '../music/music.dart';
import '../shared/palette.dart';

class FretboardView extends StatelessWidget {
  final int frets;
  final List<int>? fingering;
  final Set<int>? highlightPitchClasses;
  final int? rootPitchClass;
  final bool showAllNotes;
  final bool showMutedNotes;
  final bool mutedMarkers;
  final bool darkBoard;
  final double cellWidth, cellHeight;
  final bool fitToWidth;
  final ScrollController? controller;
  final ValueChanged<int>? onNoteTap;

  const FretboardView({
    super.key,
    this.frets = 15,
    this.fingering,
    this.highlightPitchClasses,
    this.rootPitchClass,
    this.showAllNotes = true,
    this.showMutedNotes = false,
    this.mutedMarkers = false,
    this.darkBoard = true,
    this.cellWidth = 49,
    this.cellHeight = 37,
    this.fitToWidth = false,
    this.controller,
    this.onNoteTap,
  });

  @override
  Widget build(BuildContext context) {
    final board = darkBoard
        ? LunaPalette.fretboard
        : Theme.of(context).colorScheme.surfaceContainerHighest;
    final cell = darkBoard
        ? LunaPalette.fretCell
        : Theme.of(context).colorScheme.surface;
    final muted = darkBoard
        ? LunaPalette.whiteMuted
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 42 + (frets + 1) * cellWidth;
        final fittedCellWidth = fitToWidth
            ? ((availableWidth - 42) / (frets + 1))
                  .clamp(12.0, cellWidth)
                  .toDouble()
            : cellWidth;
        final fittedCellHeight = fitToWidth
            ? (fittedCellWidth * .92).clamp(22.0, 42.0).toDouble()
            : cellHeight;
        final desiredWidth = 42 + (frets + 1) * fittedCellWidth;
        final boardWidth = desiredWidth < availableWidth
            ? desiredWidth
            : availableWidth;
        return Container(
          width: boardWidth,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: board,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Column(
                children: [
                  const SizedBox(height: 24, width: 26),
                  for (var s = 5; s >= 0; s--)
                    SizedBox(
                      height: fittedCellHeight,
                      width: 26,
                      child: Center(
                        child: Text(
                          '${6 - s}',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: Scrollbar(
                  controller: controller,
                  thumbVisibility: controller != null,
                  child: SingleChildScrollView(
                    controller: controller,
                    scrollDirection: Axis.horizontal,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            for (var fret = 0; fret <= frets; fret++)
                              SizedBox(
                                width: fittedCellWidth,
                                height: 24,
                                child: Center(
                                  child: Text(
                                    '$fret',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        for (var s = 5; s >= 0; s--)
                          Row(
                            children: [
                              for (var fret = 0; fret <= frets; fret++)
                                _cell(
                                  context,
                                  s,
                                  fret,
                                  cell,
                                  muted,
                                  fittedCellWidth,
                                  fittedCellHeight,
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _cell(
    BuildContext context,
    int stringIndex,
    int fret,
    Color cell,
    Color muted,
    double cellWidth,
    double cellHeight,
  ) {
    final midi = tuning[stringIndex] + fret;
    final pitch = midi % 12;
    final selected = highlightPitchClasses != null
        ? highlightPitchClasses!.contains(pitch)
        : showAllNotes
        ? true
        : fingering != null && fingering![stringIndex] == fret;
    final isRoot = rootPitchClass == pitch;
    return InkWell(
      onTap: onNoteTap == null ? null : () => onNoteTap!(midi),
      child: Container(
        width: cellWidth,
        height: cellHeight,
        decoration: BoxDecoration(
          color: fret == 0
              ? (darkBoard ? LunaPalette.fretZero : cell)
              : cell,
          border: Border(
            right: BorderSide(
              color: muted.withValues(alpha: .28),
              width: fret == 0 ? 2.5 : 1,
            ),
            bottom: BorderSide(color: muted.withValues(alpha: .28), width: .7),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: .7 + (5 - stringIndex) * .27,
              color: muted.withValues(alpha: .4),
            ),
            if (selected)
              CircleAvatar(
                radius: (cellHeight < 40 ? 14.0 : 15.0)
                    .clamp(1.0, (cellWidth - 2) / 2)
                    .clamp(1.0, (cellHeight - 2) / 2)
                    .toDouble(),
                backgroundColor: isRoot
                    ? LunaPalette.fretRoot
                    : LunaPalette.fretNote,
                child: Text(
                  notes[pitch],
                  style: TextStyle(
                    color: LunaPalette.fretText,
                    fontSize: (cellHeight < 40 ? 11.0 : 12.0)
                        .clamp(7.0, cellWidth * .52)
                        .toDouble(),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else if (showMutedNotes && highlightPitchClasses != null)
              CircleAvatar(
                radius: (cellHeight < 40 ? 14.0 : 15.0)
                    .clamp(1.0, (cellWidth - 2) / 2)
                    .clamp(1.0, (cellHeight - 2) / 2)
                    .toDouble(),
                backgroundColor: LunaPalette.fretMuted.withValues(alpha: .42),
                child: Text(
                  notes[pitch],
                  style: TextStyle(
                    color: LunaPalette.white.withValues(alpha: .62),
                    fontSize: (cellHeight < 40 ? 11.0 : 12.0)
                        .clamp(7.0, cellWidth * .52)
                        .toDouble(),
                  ),
                ),
              )
            else if (mutedMarkers &&
                fret == 0 &&
                fingering != null &&
                fingering![stringIndex] < 0)
              const Text(
                '×',
                style: TextStyle(
                  color: LunaPalette.white,
                  backgroundColor: Color(0xff28252d),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
