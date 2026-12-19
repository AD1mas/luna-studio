import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'arrangement.dart';

class MixerWorkspace extends StatelessWidget {
  const MixerWorkspace({
    super.key,
    required this.tracks,
    required this.masterVolume,
    required this.trackVolumes,
    required this.muted,
    required this.solo,
    required this.onMasterVolumeChanged,
    required this.onTrackVolumeChanged,
    required this.onTrackVolumeChangeEnd,
    required this.onTrackMixChanged,
    required this.soundFontModule,
    required this.onAudioDiagnostic,
  });

  final List<ArrangementTrack> tracks;
  final ValueListenable<double> masterVolume;
  final Map<String, double> trackVolumes;
  final Map<String, bool> muted;
  final Map<String, bool> solo;
  final ValueChanged<double> onMasterVolumeChanged;
  final void Function(String trackId, double value) onTrackVolumeChanged;
  final VoidCallback onTrackVolumeChangeEnd;
  final void Function(String trackId, {bool? mute, bool? isSolo})
  onTrackMixChanged;
  final Widget soundFontModule;
  final VoidCallback onAudioDiagnostic;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tune),
              const SizedBox(width: 8),
              Text('Мікшер', style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Кожна доріжка регулюється окремо. MASTER — фінальний рівень усього міксу після всіх доріжок.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: onAudioDiagnostic,
              icon: const Icon(Icons.graphic_eq, size: 18),
              label: const Text('Діагностика звуку'),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ValueListenableBuilder<double>(
                  valueListenable: masterVolume,
                  builder: (context, value, _) => _MasterFader(
                    volume: value,
                    onChanged: onMasterVolumeChanged,
                  ),
                ),
                const SizedBox(width: 8),
                const SizedBox(height: 148, child: VerticalDivider(width: 1)),
                const SizedBox(width: 8),
                for (final track in tracks)
                  _TrackFader(
                    track: track,
                    volume: trackVolumes[track.id] ?? track.volume,
                    muted: muted[track.id] ?? track.muted,
                    solo: solo[track.id] ?? track.solo,
                    onVolumeChanged: (value) =>
                        onTrackVolumeChanged(track.id, value),
                    onVolumeChangeEnd: onTrackVolumeChangeEnd,
                    onMuteChanged: (value) =>
                        onTrackMixChanged(track.id, mute: value),
                    onSoloChanged: (value) =>
                        onTrackMixChanged(track.id, isSolo: value),
                  ),
              ],
            ),
          ),
          const Divider(height: 24),
          soundFontModule,
        ],
      ),
    ),
  );
}

class _MasterFader extends StatelessWidget {
  const _MasterFader({required this.volume, required this.onChanged});

  final double volume;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 66,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'MASTER',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 38,
          height: 118,
          child: RotatedBox(
            quarterTurns: 3,
            child: SizedBox(
              width: 118,
              child: Slider(
                value: volume,
                min: 0,
                max: 1,
                divisions: 40,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
        Text(
          '${(volume * 100).round()}%',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: 4),
        const Icon(Icons.output, size: 18),
      ],
    ),
  );
}

class _TrackFader extends StatefulWidget {
  const _TrackFader({
    required this.track,
    required this.volume,
    required this.muted,
    required this.solo,
    required this.onVolumeChanged,
    required this.onVolumeChangeEnd,
    required this.onMuteChanged,
    required this.onSoloChanged,
  });

  final ArrangementTrack track;
  final double volume;
  final bool muted;
  final bool solo;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onVolumeChangeEnd;
  final ValueChanged<bool> onMuteChanged;
  final ValueChanged<bool> onSoloChanged;

  @override
  State<_TrackFader> createState() => _TrackFaderState();
}

class _TrackFaderState extends State<_TrackFader> {
  late double _volume = widget.volume;
  late bool _muted = widget.muted;
  late bool _solo = widget.solo;

  @override
  void didUpdateWidget(covariant _TrackFader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.volume != widget.volume) _volume = widget.volume;
    if (oldWidget.muted != widget.muted) _muted = widget.muted;
    if (oldWidget.solo != widget.solo) _solo = widget.solo;
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 84,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.track.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 38,
          height: 118,
          child: RotatedBox(
            quarterTurns: 3,
            child: SizedBox(
              width: 118,
              child: Slider(
                value: _volume,
                min: 0,
                max: 1,
                divisions: 40,
                onChanged: (value) {
                  setState(() => _volume = value);
                  widget.onVolumeChanged(value);
                },
                onChangeEnd: (_) => widget.onVolumeChangeEnd(),
              ),
            ),
          ),
        ),
        Text(
          '${(_volume * 100).round()}%',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: _muted ? 'Увімкнути доріжку' : 'Вимкнути доріжку',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              onPressed: () {
                final next = !_muted;
                setState(() {
                  _muted = next;
                  if (next) _solo = false;
                });
                widget.onMuteChanged(next);
              },
              icon: Icon(
                _muted ? Icons.volume_off : Icons.volume_up,
                size: 16,
              ),
            ),
            IconButton(
              tooltip: _solo
                  ? 'Вимкнути Solo'
                  : 'Слухати лише цю доріжку',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              onPressed: () {
                final next = !_solo;
                setState(() => _solo = next);
                widget.onSoloChanged(next);
              },
              icon: Icon(
                _solo ? Icons.headphones : Icons.headphones_outlined,
                size: 16,
              ),
              color: _solo ? Theme.of(context).colorScheme.primary : null,
            ),
          ],
        ),
      ],
    ),
  );
}
