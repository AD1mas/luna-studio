import 'package:material_ui/material_ui.dart';
import '../music/music.dart';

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
    this.controller,
    this.onNoteTap,
  });

  @override
  Widget build(BuildContext context) {
    final board = darkBoard
        ? const Color(0xff28252d)
        : Theme.of(context).colorScheme.surfaceContainerHighest;
    final cell = darkBoard
        ? const Color(0xff302c35)
        : Theme.of(context).colorScheme.surface;
    final muted = darkBoard
        ? Colors.white70
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return LayoutBuilder(
      builder: (context, constraints) {
        final desiredWidth = 42 + (frets + 1) * cellWidth;
        final boardWidth = desiredWidth < constraints.maxWidth
            ? desiredWidth
            : constraints.maxWidth;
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
                      height: cellHeight,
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
                                width: cellWidth,
                                height: 24,
                                child: Center(
                                  child: Text(
                                    '$fret',
                                    style: TextStyle(color: muted, fontSize: 11),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        for (var s = 5; s >= 0; s--)
                          Row(
                            children: [
                              for (var fret = 0; fret <= frets; fret++)
                                _cell(context, s, fret, cell, muted),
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
              ? (darkBoard ? const Color(0xff39333f) : cell)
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
                radius: cellHeight < 40 ? 14 : 15,
                backgroundColor: isRoot
                    ? const Color(0xffa6d6bd)
                    : const Color(0xffe5c18d),
                child: Text(
                  notes[pitch],
                  style: TextStyle(
                    color: const Color(0xff25212b),
                    fontSize: cellHeight < 40 ? 11 : 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else if (showMutedNotes && highlightPitchClasses != null)
              CircleAvatar(
                radius: cellHeight < 40 ? 14 : 15,
                backgroundColor: const Color(0xff77727d).withValues(alpha: .42),
                child: Text(
                  notes[pitch],
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .62),
                    fontSize: cellHeight < 40 ? 11 : 12,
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
                  color: Colors.white,
                  backgroundColor: Color(0xff28252d),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
