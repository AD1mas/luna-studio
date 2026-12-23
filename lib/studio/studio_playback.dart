part of 'studio.dart';

extension _StudioPlayback on _StudioState {
  int? get playbackBpm => practiceBpm ?? song.bpm;

  Future<int?> ensurePlaybackBpm({bool force = false}) async {
    final currentTempo = playbackBpm;
    if (currentTempo != null && !force) return currentTempo;
    final controller = TextEditingController(
      text: (currentTempo ?? 100).toString(),
    );
    String? error;
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, updateDialog) => AlertDialog(
          title: Text(
            song.bpm == null
                ? 'Тимчасовий темп репетиції'
                : 'Темп цієї репетиції',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.bpm == null
                    ? 'Цей темп потрібен лише для метронома й автоматичного переходу між акордами. BPM самої пісні залишиться невизначеним.'
                    : 'Це тимчасова швидкість для поточної репетиції. Збережений темп пісні не зміниться.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Темп · 40–200 BPM',
                  errorText: error,
                ),
                onChanged: (_) => updateDialog(() => error = null),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Не зараз'),
            ),
            if (song.bpm != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, -1),
                child: const Text('Темп пісні'),
              ),
            FilledButton(
              onPressed: () {
                final value = int.tryParse(controller.text.trim());
                if (value == null || value < 40 || value > 200) {
                  updateDialog(
                    () => error = 'Вкажи значення від 40 до 200.',
                  );
                  return;
                }
                Navigator.pop(ctx, value);
              },
              child: const Text('Для цієї репетиції'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (selected == null || !mounted) return null;
    if (selected < 0) {
      updateState(() => practiceBpm = null);
      return song.bpm;
    }
    updateState(() => practiceBpm = selected);
    return selected;
  }
  Future<void> sound(List<int> midi) async {
    try {
      final data = cache.putIfAbsent(midi.join(','), () => strum(midi));
      await player.play(BytesSource(data, mimeType: 'audio/wav'));
    } catch (_) {
      info('Не вдалося увімкнути звук у цьому браузері');
    }
  }

  Future<void> custom(Chord c) async {
    if (playing) loop();
    final track = selected;
    final frets = [...fingering(c)];
    final result = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => LunaDialog(
          title: Text('Своя аплікатура · ${c.label}'),
          content: Column(
            children: [
              const Text(
                'Від басової струни до першої. × — заглушено, 0 — відкрита. Лади відносно капо.',
              ),
              for (int j = 0; j < 6; j++)
                Row(
                  children: [
                    Expanded(
                      child: Text('${6 - j} · ${notes[tuning[j] % 12]}'),
                    ),
                    IconButton(
                      onPressed: frets[j] < 0
                          ? null
                          : () => update(() => frets[j]--),
                      icon: const Icon(Icons.remove),
                    ),
                    SizedBox(
                      width: 32,
                      child: Text(
                        frets[j] < 0 ? '×' : '${frets[j]}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      onPressed: frets[j] >= 15
                          ? null
                          : () => update(() => frets[j]++),
                      icon: const Icon(Icons.add),
                    ),
                    Text(
                      frets[j] < 0 ? '–' : notes[(tuning[j] + frets[j]) % 12],
                    ),
                  ],
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Назад'),
            ),
            FilledButton(
              onPressed: frets.any((f) => f >= 0)
                  ? () => Navigator.pop(ctx, frets)
                  : null,
              child: const Text('Для цієї пісні'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    track.fingers[c.label] = result;
    hit(pos);
    await save();
  }

  List<int> fingering(Chord c) => selected.fingers[c.label] ?? c.shape;
  void hit(int i) {
    final f = fingering(song.chords[i]);
    updateState(() => pos = i);
    if (performanceMode) followChordInText(i);
    if (!lib.muted)
      sound([
        for (int j = 0; j < 6; j++)
          if (f[j] >= 0) tuning[j] + f[j] + capoOf(song.body),
      ]);
    if (neck.hasClients && f.any((n) => n >= 0)) {
      final offset =
          (f.where((v) => v >= 0).reduce((a, b) => a < b ? a : b) - 1) * 49.0;
      neck.jumpTo(offset.clamp(0.0, neck.position.maxScrollExtent));
    }
  }

  void scrollFrame(Duration elapsed) {
    if (!mounted || !autoScroll || !page.hasClients) return;
    final previous = lastScrollTick;
    lastScrollTick = elapsed;
    if (previous == null) return;
    final seconds = (elapsed - previous).inMicroseconds / 1000000;
    final next = page.offset + scrollSpeed * seconds;
    if (next >= page.position.maxScrollExtent) {
      stopAutoScroll();
    } else if (seconds > 0) {
      page.jumpTo(next);
    }
  }

  void stopAutoScroll() {
    scrollTicker?.stop();
    lastScrollTick = null;
    if (mounted && autoScroll) {
      updateState(() => autoScroll = false);
    } else {
      autoScroll = false;
    }
  }

  void toggleAutoScroll() {
    if (performanceMode) return;
    if (autoScroll) {
      scrollControlsVisible = true;
      stopAutoScroll();
      return;
    }
    if (!page.hasClients || page.position.maxScrollExtent <= 0) {
      info('Пісня ще не потребує прокручування.');
      return;
    }
    lastScrollTick = null;
    updateState(() {
      autoScroll = true;
      scrollControlsVisible = true;
    });
    scrollTicker?.start();
  }

  void startMetronome([int? bpm]) {
    final tempo = bpm ?? playbackBpm;
    if (tempo == null) return;
    metronomeTimer?.cancel();
    metronomeBeat = 0;
    final compound =
        song.meterDenominator == 8 &&
        song.meterNumerator >= 6 &&
        song.meterNumerator % 3 == 0;
    final interval = Duration(
      milliseconds:
          (60000 / tempo * 4 / song.meterDenominator * (compound ? 3 : 1))
              .round()
              .clamp(1, 60000)
              .toInt(),
    );
    metronomeTick();
    metronomeTimer = Timer.periodic(interval, (_) => metronomeTick());
  }

  Future<void> metronomeTick() async {
    if (!metronomeOn) return;
    final compound =
        song.meterDenominator == 8 &&
        song.meterNumerator >= 6 &&
        song.meterNumerator % 3 == 0;
    final midi = metronomeBeat == 0
        ? 84
        : compound
        ? 80
        : 76;
    try {
      final data = cache.putIfAbsent('click-$midi', () => clickSample(midi));
      await metronomePlayer.play(BytesSource(data, mimeType: 'audio/wav'));
    } catch (_) {}
    final beatsPerBar = compound
        ? song.meterNumerator ~/ 3
        : song.meterNumerator;
    metronomeBeat = (metronomeBeat + 1) % beatsPerBar;
  }

  Future<void> toggleMetronome() async {
    if (metronomeOn) {
      metronomeTimer?.cancel();
      metronomePlayer.stop();
      updateState(() => metronomeOn = false);
      return;
    }
    final tempo = await ensurePlaybackBpm();
    if (!mounted || tempo == null) return;
    updateState(() => metronomeOn = true);
    startMetronome(tempo);
  }

  Duration chordStepDuration(int tempo) {
    final compound =
        song.meterDenominator == 8 &&
        song.meterNumerator >= 6 &&
        song.meterNumerator % 3 == 0;
    final beatsPerBar = compound
        ? song.meterNumerator ~/ 3
        : song.meterNumerator;
    final beatMilliseconds =
        60000 / tempo * 4 / song.meterDenominator * (compound ? 3 : 1);
    return Duration(
      milliseconds: (beatMilliseconds * beatsPerBar)
          .round()
          .clamp(1, 60000)
          .toInt(),
    );
  }

  void followChordInText(int index) {
    if (!performanceMode || index < 0 || index >= chordAnchors.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !performanceMode || index >= chordAnchors.length) return;
      final target = chordAnchors[index].currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: .28,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> togglePerformanceMode() async {
    if (playing && performanceMode) {
      timer?.cancel();
      updateState(() {
        playing = false;
        performanceMode = false;
      });
      await player.stop();
      return;
    }
    if (playing) {
      timer?.cancel();
      updateState(() => playing = false);
      await player.stop();
    }
    if (song.chords.isEmpty) return;
    final tempo = await ensurePlaybackBpm();
    if (!mounted || tempo == null) return;
    stopAutoScroll();
    updateState(() {
      playing = true;
      performanceMode = true;
      scrollControlsVisible = false;
    });
    hit(pos);
    timer = Timer.periodic(chordStepDuration(tempo), (_) {
      if (!mounted || !playing || !performanceMode || song.chords.isEmpty) {
        return;
      }
      hit((pos + 1) % song.chords.length);
    });
  }

  Future<void> loop() async {
    if (playing) {
      timer?.cancel();
      updateState(() {
        playing = false;
        performanceMode = false;
      });
      await player.stop();
      stopAutoScroll();
      return;
    }
    if (song.chords.isEmpty) return;
    final tempo = await ensurePlaybackBpm();
    if (!mounted || tempo == null) return;
    timer?.cancel();
    updateState(() {
      playing = true;
      performanceMode = false;
    });
    hit(pos);
    timer = Timer.periodic(
      chordStepDuration(tempo),
      (_) {
        if (!mounted || !playing || song.chords.isEmpty) return;
        hit((pos + 1) % song.chords.length);
      },
    );
  }
}
