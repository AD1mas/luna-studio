  Future<void> regeneratePart(String trackId) async {
    final current = arrangement;
    final project = backingProject;
    if (current == null ||
        project == null ||
        !_generatedTrackIds.contains(trackId) ||
        !current.tracks.any((track) => track.id == trackId)) {
      return;
    }
    await stopPlayback();
    if (!mounted) return;
    setState(() {
      generating = true;
      error = null;
    });
    try {
      final fallbackChords = BackingTrackEngine.parseProgression(
        progression.text,
      );
      if (fallbackChords.isEmpty) {
        throw StateError('Немає акордів для перегенерації.');
      }

      final rerollNonce = ++_partSeed;
      final updatedSections = <SongSection>[];
      for (final section in project.sections) {
        updatedSections.add(
          SongSection(
            id: section.id,
            name: section.name,
            role: section.role,
            profile: section.profile,
            segments: [
              for (final segment in section.segments)
                () {
                  final oldState = segment.partStates
                      .where((state) => state.trackId == trackId)
                      .firstOrNull;
                  if (oldState?.locked == true) {
                    throw StateError('Партія «$trackId» заблокована.');
                  }
                  final oldSeed = oldState?.seed ??
                      _partSeedFor(project.seed, segment.id, trackId);
                  final nextSeed = SeededRandom(oldSeed)
                      .deriveSeed('reroll:$rerollNonce');
                  final states = <PartGenerationState>[
                    for (final id in _generatedTrackIds)
                      if (id == trackId)
                        PartGenerationState(
                          trackId: id,
                          seed: nextSeed,
                          generatorVersion: project.generatorVersion,
                        )
                      else
                        segment.partStates
                                .where((state) => state.trackId == id)
                                .firstOrNull ??
                            PartGenerationState(
                              trackId: id,
                              seed: _partSeedFor(project.seed, segment.id, id),
                              generatorVersion: project.generatorVersion,
                            ),
                  ];
                  return MusicalSegment(
                    id: segment.id,
                    name: segment.name,
                    durationBars: segment.durationBars,
                    harmony: segment.harmony,
                    partStates: states,
                  );
                }(),
            ],
          ),
        );
      }

      final allPartNotes = <ArrangementNote>[];
      var offset = 0;
      for (final section in updatedSections) {
        for (final segment in section.segments) {
          final segmentChords = <Chord>[];
          for (var bar = 0; bar < segment.durationBars; bar++) {
            final tick = bar * current.ticksPerBar;
            HarmonyEvent? event;
            for (final candidate in segment.harmony) {
              if (candidate.startTick <= tick &&
                  candidate.startTick + candidate.durationTicks > tick) {
                event = candidate;
                break;
              }
            }
            final chord = event == null ? null : Chord.parse(event.chord);
            segmentChords.add(
              chord ?? fallbackChords[bar % fallbackChords.length],
            );
          }
          final generated = GenrePatternGenerator.generate(
            id: 'segment_${segment.id}',
            songId: current.songId,
            name: segment.name,
            chords: segmentChords,
            bpm: current.bpm,
            beatsPerBar: current.meterNumerator,
            meterDenominator: current.meterDenominator,
            barsPerChord: 1,
            style: style,
            keyRoot: current.keyRoot,
            keyMode: current.keyMode,
            keyScale: project.keyContext?.scale ?? _scaleForGenre(),
            profile: section.profile,
            seed: _segmentSeedFor(project.seed, segment.id),
            trackSeeds: {
              for (final state in segment.partStates) state.trackId: state.seed,
            },
          );
          allPartNotes.addAll(
            generated.notes
                .where((note) => note.trackId == trackId)
                .map(
                  (note) => ArrangementNote(
                    id: 'regen_${trackId}_${segment.id}_${note.id}',
                    trackId: note.trackId,
                    startTick: note.startTick + offset,
                    durationTicks: note.durationTicks,
                    midi: note.midi,
                    velocity: note.velocity,
                  ),
                ),
          );
          offset += generated.loopEndTick;
        }
      }

      final updatedNotes = [
        ...current.notes.where((note) => note.trackId != trackId),
        ...allPartNotes,
      ]..sort((a, b) {
          final tick = a.startTick.compareTo(b.startTick);
          if (tick != 0) return tick;
          final track = a.trackId.compareTo(b.trackId);
          return track != 0 ? track : a.id.compareTo(b.id);
        });
      final updated = current.copyWith(notes: updatedNotes);
      if (!updated.isValid) {
        throw StateError('Згенерована партія має некоректну структуру.');
      }
      if (!mounted) return;
      setState(() {
        arrangement = updated;
        songSections = updatedSections;
        backingProject = BackingProject(
          id: project.id,
          name: project.name,
          arrangement: updated,
          sections: List<SongSection>.unmodifiable(updatedSections),
          genrePresetId: project.genrePresetId,
          seed: project.seed,
          generatorVersion: project.generatorVersion,
          keyContext: project.keyContext,
        );
        arrangementDirty = false;
        generating = false;
      });
    } catch (exception) {
      if (mounted) {
        setState(() {
          error = 'Не вдалося перегенерувати партію: $exception';
          generating = false;
        });
      }
    }
  }

  String _midiName(int midi) {
    const names = [
      'C',
      'C#',
      'D',
      'D#',
      'E',
      'F',
      'F#',
      'G',
      'G#',
      'A',
      'A#',
      'B',
    ];
    return '${names[midi % 12]}${midi ~/ 12 - 1}';
  }

  Future<void> _editArrangementNote([ArrangementNote? existing]) async {
    final current = arrangement;
    if (current == null || current.tracks.isEmpty) return;
    final midiController = TextEditingController(
      text: (existing?.midi ?? 60).toString(),
    );
    final startController = TextEditingController(
      text: (existing?.startTick ?? current.loopStartTick).toString(),
    );
    final durationController = TextEditingController(
      text: (existing?.durationTicks ?? 480).toString(),
    );
    final velocityController = TextEditingController(
      text: (existing?.velocity ?? .75).toStringAsFixed(2),
    );
    var selectedTrack = existing?.trackId ?? current.tracks.first.id;
    final edited = await showDialog<ArrangementNote>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(
            existing == null ? 'Додати музичну подію' : 'Редагувати подію',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedTrack,
                  decoration: const InputDecoration(labelText: 'Доріжка'),
                  items: current.tracks
                      .map(
                        (track) => DropdownMenuItem(
                          value: track.id,
                          child: Text(track.name),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      refresh(() => selectedTrack = value ?? selectedTrack),
                ),
                TextField(
                  controller: midiController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'MIDI нота (0–127)',
                  ),
                ),
                TextField(
                  controller: startController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Початок у тіках',
                  ),
                ),
                TextField(
                  controller: durationController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Тривалість у тіках',
                  ),
                ),
                TextField(
                  controller: velocityController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Velocity (0–1)',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Час зберігається в музичних тіках, а не в секундах — зміна BPM не зсуває ноти.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Скасувати'),
            ),
            FilledButton(
              onPressed: () {
                final midi = int.tryParse(midiController.text);
                final start = int.tryParse(startController.text);
                final duration = int.tryParse(durationController.text);
                final velocity = double.tryParse(
                  velocityController.text.replaceAll(',', '.'),
                );
                if (midi == null ||
                    start == null ||
                    duration == null ||
                    velocity == null ||
                    midi < 0 ||
                    midi > 127 ||
                    start < current.loopStartTick ||
                    duration < 1 ||
                    start + duration > current.loopEndTick ||
                    !velocity.isFinite ||
                    velocity < 0 ||
                    velocity > 1) {
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  ArrangementNote(
                    id:
                        existing?.id ??
                        'manual_${DateTime.now().microsecondsSinceEpoch}',
                    trackId: selectedTrack,
                    startTick: start,
                    durationTicks: duration,
                    midi: midi,
                    velocity: velocity,
                  ),
                );
              },
              child: const Text('Застосувати'),
            ),
          ],
        ),
      ),
    );
    midiController.dispose();
    startController.dispose();
    durationController.dispose();
    velocityController.dispose();
    if (edited == null || !mounted) return;
    final notes =
        [...current.notes.where((note) => note.id != edited.id), edited]
          ..sort((a, b) {
            final byTick = a.startTick.compareTo(b.startTick);
            return byTick != 0 ? byTick : a.trackId.compareTo(b.trackId);
          });
    final updated = current.copyWith(notes: notes);
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => arrangement = updated);
    if (wasPlaying) {
      await _restartPlayback(
        updated: updated,
        fromTick: position,
        useLoop: looping,
      );
    }
  }

  Future<void> _deleteArrangementNote(ArrangementNote note) async {
    final current = arrangement;
    if (current == null) return;
    final updated = current.copyWith(
      notes: current.notes.where((item) => item.id != note.id).toList(),
    );
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => arrangement = updated);
    if (wasPlaying) {
      await _restartPlayback(
        updated: updated,
        fromTick: position,
        useLoop: looping,
      );
    }
  }

  int _tickFromProgress(MusicArrangement current, double progress) {
    final fraction = progress.clamp(0.0, 1.0);
    return (current.loopStartTick +
            fraction * (current.loopEndTick - current.loopStartTick))
        .round()
        .clamp(current.loopStartTick, current.loopEndTick - 1)
        .toInt();
  }

  Future<void> _seekToTick(int requestedTick) async {
    final current = arrangement;
    if (current == null || arrangementDirty) return;
    final target = requestedTick
        .clamp(current.loopStartTick, current.loopEndTick - 1)
        .toInt();
    _seeking = false;
    if (playing) {
      await _restartPlayback(
        updated: current,
        fromTick: target,
        useLoop: looping,
      );
    } else {
      setState(() {
        resumeTick = target;
        playheadTick = target;
        _playheadPosition.value = target;
      });
    }
  }

  Future<void> _restartPlayback({
    required MusicArrangement updated,
    required int fromTick,
    required bool useLoop,
  }) async {
    if (!mounted) return;
    _setPlaying(false);
    resumeTick = fromTick;
    playheadTick = fromTick;
    _playheadPosition.value = fromTick;
    _stopPositionUpdates();
    try {
      await audio.start(
        updated,
        looping: useLoop,
        fromTick: fromTick,
        masterVolume: volume,
      );
      if (mounted) {
        setState(() => _audioError = null);
        _setPlaying(audio.isPlaying);
        if (audio.isPlaying) _startPositionUpdates();
      }
    } catch (exception) {
      _stopPositionUpdates();
      if (mounted) {
        setState(() {
          _setPlaying(false);
          _audioError = 'Помилка аудіорушія: $exception';
        });
      }
    }
  }

  Future<void> togglePlayback() async {
    final current = arrangement;
    if (current == null || arrangementDirty) return;
    if (playing) {
      final position = await audio.pause();
      _stopPositionUpdates();
      if (!mounted) return;
      _setPlaying(false);
      resumeTick = position;
      playheadTick = position;
      _playheadPosition.value = position;
      return;
    }
    try {
      final startTick = resumeTick >= current.loopEndTick
          ? current.loopStartTick
          : resumeTick;
      await audio.start(
        current,
        looping: looping,
        fromTick: startTick,
        masterVolume: volume,
      );
      if (mounted) {
        _setPlaying(audio.isPlaying);
        if (audio.isPlaying) _startPositionUpdates();
      }
    } catch (exception) {
      _stopPositionUpdates();
      if (mounted) {
        setState(() => _audioError = 'Помилка аудіорушія: $exception');
      }
    }
  }

  void updateTrackMix(
    String trackId, {
    bool? mute,
    bool? isSolo,
  }) {
    final current = arrangement;
    muted[trackId] = mute ?? muted[trackId] ?? false;
    solo[trackId] = isSolo ?? solo[trackId] ?? false;
    // Muting the currently soloed channel should not leave the whole mix silent.
    if (mute == true && solo[trackId] == true) solo[trackId] = false;
    if (current == null) return;
    final updated = current.copyWith(tracks: _applyMix(current.tracks));
    audio.setTrackMix(updated.tracks);
    arrangement = updated;
  }

  void updateTrackVolume(String trackId, double value) {
    trackVolumes[trackId] = value;
    audio.setTrackVolume(trackId, value);
  }

  Future<void> commitTrackVolumeChange() async {
    final current = arrangement;
    if (current == null) return;
    final updated = current.copyWith(tracks: _applyMix(current.tracks));
    audio.setTrackMix(updated.tracks);
    arrangement = updated;
  }

  Future<void> importSoundFont() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['sf2', 'sf3'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      if (mounted) {
        setState(() => error = 'Не вдалося прочитати файл SoundFont.');
      }
      return;
    }

    await stopPlayback();
    if (!mounted) return;
    setState(() {
      loadingSoundFont = true;
      error = null;
    });
    try {
      await audio.loadSoundFont(bytes);
      if (!mounted) return;
      setState(() {
        soundFontFilename = file.name;
        selectedPresets.clear();
      });
    } catch (exception) {
      if (mounted) {
        setState(() => error = 'Не вдалося завантажити SoundFont: $exception');
      }
    } finally {
      if (mounted) setState(() => loadingSoundFont = false);
    }
  }

  Future<void> selectSoundFontPreset(String trackId, Preset? preset) async {
    if (playing) await stopPlayback();
    audio.setTrackPreset(trackId, preset);
    if (mounted) {
      setState(() => selectedPresets[trackId] = preset);
    }
  }

  Future<void> clearSoundFont() async {
    if (playing) await stopPlayback();
    await audio.clearSoundFont();
    if (mounted) {
      setState(() {
        soundFontFilename = null;
        selectedPresets.clear();
      });
    }
  }

  void updateMasterVolume(double value) {
    volume = value;
    _masterVolume.value = value;
    unawaited(audio.setMasterVolume(value));
  }

  Future<void> updateLooping(bool value) async {
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => looping = value);
    if (wasPlaying && arrangement != null) {
      await _restartPlayback(
        updated: arrangement!,
        fromTick: position,
        useLoop: value,
      );
    }
  }

  String _formatDuration(double seconds) {
    final total = seconds.round();
    final minutes = total ~/ 60;
    final remaining = total % 60;
    return '$minutes:${remaining.toString().padLeft(2, '0')}';
  }

  int _workspaceView = 0;
  int _structureSeed = 0;
  final ValueNotifier<Offset> _fretboardOffset = ValueNotifier<Offset>(
    const Offset(12, 12),
  );

  @override
  Widget build(BuildContext context) {
    final panels = switch (_workspaceView) {
      0 => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'timeline',
          title: 'Таймлайн композиції',
          child: _songStructureOverview(),
        ),
      ],
      1 => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'timeline',
          title: 'Повна звукова доріжка',
          child: _arrangementOverview(title: 'ПОВНА ЗВУКОВА ДОРІЖКА'),
        ),
        if (arrangement != null) ...[
          WorkspacePanelSpec(
            id: 'melody',
            title: 'Мелодія · Piano roll',
            child: MelodyPianoRoll(
              arrangement: arrangement,
              onEdit: (note) => _editArrangementNote(note),
            ),
          ),
          WorkspacePanelSpec(
            id: 'events',
            title: 'Музичні події',
            child: _eventEditorModule(),
          ),
        ],
      ],
      _ => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'harmony',
          title: 'Гармонія',
          child: _harmonyModule(),
        ),
        WorkspacePanelSpec(
          id: 'tonality',
          title: 'Тональність і гама',
          child: _keyModule(),
        ),
        WorkspacePanelSpec(
          id: 'rhythm',
          title: 'Ритм і характер',
          child: _rhythmModule(),
        ),
        WorkspacePanelSpec(
          id: 'mixer',
          title: 'Мікшер та інструменти',
          child: _mixerModule(),
        ),
        WorkspacePanelSpec(
          id: 'library',
          title: 'Мої бекінги',
          child: _savedModule(),
        ),
      ],
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Backing Studio'),
        actions: [
          if (MediaQuery.sizeOf(context).width < 600)
            PopupMenuButton<int>(
              tooltip: 'Розділи робочого простору',
              initialValue: _workspaceView,
              onSelected: (value) => setState(() => _workspaceView = value),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 0,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.view_timeline),
                    title: Text('Таймлайн сегментів'),
                  ),
                ),
                PopupMenuItem(
                  value: 1,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.graphic_eq),
                    title: Text('Повна звукова доріжка'),
                  ),
                ),
                PopupMenuItem(
                  value: 2,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.tune),
                    title: Text('Інструменти'),
                  ),
                ),
              ],
              icon: const Icon(Icons.more_horiz),
            )
          else ...[
            IconButton(
              tooltip: 'Таймлайн сегментів',
              onPressed: () => setState(() => _workspaceView = 0),
              icon: Icon(
                Icons.view_timeline,
                color: _workspaceView == 0
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            IconButton(
              tooltip: 'Повна звукова доріжка',
              onPressed: () => setState(() => _workspaceView = 1),
              icon: Icon(
                Icons.graphic_eq,
                color: _workspaceView == 1
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            IconButton(
              tooltip: 'Інструменти',
              onPressed: () => setState(() => _workspaceView = 2),
              icon: Icon(
                Icons.tune,
                color: _workspaceView == 2
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: VerticalDivider(width: 1),
            ),
          ],
          IconButton(
            key: const ValueKey('toggle-fretboard-visibility'),
            tooltip: _showFretboard ? 'Приховати гриф' : 'Показати гриф',
            onPressed: () => setState(() => _showFretboard = !_showFretboard),
            icon: Icon(
              _showFretboard ? Icons.visibility : Icons.visibility_off,
              color: _showFretboard
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final maxOverlayWidth = constraints.maxWidth
              .clamp(1.0, 640.0)
              .toDouble();
          final minOverlayWidth = maxOverlayWidth < 280
              ? maxOverlayWidth
              : 280.0;
          final baseOverlayWidth = (constraints.maxWidth * .82)
              .clamp(
                minOverlayWidth,
                maxOverlayWidth < 560 ? maxOverlayWidth : 560.0,
              )
              .toDouble();
          final overlayWidth = (baseOverlayWidth * fretboardZoom)
              .clamp(minOverlayWidth, maxOverlayWidth)
              .toDouble();
          // The fretboard itself uses 45 * zoom logical pixels per string.
          // Keep its real content height instead of estimating it from the
          // narrower note-cell width; the scroll view below handles short
          // viewports without a RenderFlex overflow.
          final desiredOverlayHeight = 124 + 45 * fretboardZoom * 6;
          // During browser tab switches the viewport can briefly report a
          // zero/tiny height. Never pass an inverted range to num.clamp().
          final overlayHeight = constraints.maxHeight <= 1.0
              ? constraints.maxHeight
              : desiredOverlayHeight
                    .clamp(1.0, constraints.maxHeight)
                    .toDouble();
          final maxLeft = (constraints.maxWidth - overlayWidth)
              .clamp(0.0, double.infinity)
              .toDouble();
          final maxTop = (constraints.maxHeight - overlayHeight)
              .clamp(0.0, double.infinity)
              .toDouble();
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _audioFailureBanner(),
                            _workspaceIntro(),
                            if (_workspaceView == 0) _generationPanel(),
                            ModularWorkspace(panels: panels),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_showFretboard)
                Positioned.fill(
                  child: ValueListenableBuilder<Offset>(
                    valueListenable: _fretboardOffset,
                    child: RepaintBoundary(
                      child: Material(
                        elevation: 18,
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: _fretboardModule(
                          maxLeft: maxLeft,
                          maxTop: maxTop,
                        ),
                      ),
                    ),
                    builder: (context, offset, child) => Transform.translate(
                      offset: Offset(
                        offset.dx.clamp(0.0, maxLeft).toDouble(),
                        offset.dy.clamp(0.0, maxTop).toDouble(),
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: overlayWidth,
                          height: overlayHeight,
                          child: SingleChildScrollView(child: child),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: _transportDock(),
    );
  }

  Widget _audioFailureBanner() {
    final message = _audioError;
    if (message == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Аудіорушій не готовий',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(
              message,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => unawaited(_runAudioDiagnostics()),
                icon: const Icon(Icons.bug_report_outlined),
                label: const Text('Зібрати звіт'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _generationPanel() => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ГЕНЕРАЦІЯ БЕКІНГУ',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: .8,
                ),
              ),
              SizedBox(height: 3),
              Text('Створи або онови музичну основу композиції.'),
            ],
          ),
          FilledButton.icon(
            onPressed: generating || !chordsConfirmed ? null : generate,
            icon: generating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: Text(
              generating
                  ? 'Створення…'
                  : arrangement == null
                  ? 'Створити бекінг'
                  : 'Оновити бекінг',
            ),
          ),
          if (arrangement != null)
            for (final part in const [
              (id: 'melody', label: 'Мелодія'),
              (id: 'bass', label: 'Бас'),
              (id: 'harmony', label: 'Гармонія'),
              (id: 'percussion', label: 'Ударні'),
            ])
              OutlinedButton.icon(
                onPressed:
                    generating || arrangementDirty || backingProject == null
                    ? null
                    : () => regeneratePart(part.id),
                icon: const Icon(Icons.refresh, size: 16),
                label: Text('Оновити ${part.label}'),
              ),
        ],
      ),
    ),
  );

  Widget _workspaceIntro() => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.graphic_eq,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'МУЗИЧНИЙ ПРОЄКТ',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: arrangement == null
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : arrangementDirty
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                arrangement == null
                    ? 'Не створено'
                    : arrangementDirty
                    ? 'Є зміни'
                    : 'Готовий',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _projectInfoRow('Жанр', switch (style) {
          BackingStyle.acoustic => 'Акустика',
          BackingStyle.rock => 'Рок',
          BackingStyle.ballad => 'Балада',
          BackingStyle.blues => 'Блюз',
        }),
        _projectInfoRow(
          'Тональність',
          '${roots[root]} ${minorMode ? 'мінор' : 'мажор'}',
        ),
        _projectInfoRow('Кількість акордів', '${projectChordTokens.length}'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 142,
              child: Text(
                'Які акорди',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            if (!chordsConfirmed)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Icon(
                  Icons.error_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            Expanded(
              child: Text(
                projectChordTokens.isEmpty
                    ? 'Не задано'
                    : projectChordTokens.join('  ·  '),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: chordsConfirmed
                      ? null
                      : Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
                softWrap: true,
              ),
            ),
          ],
        ),
        _projectInfoRow('BPM', '$bpm'),
        _projectInfoRow('Розмір', '$meter/$meterDenominator'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 142,
              child: Text(
                'Розбиття на сегменти',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final section in songSections)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            section.name,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(
              chordsConfirmed ? Icons.check_circle : Icons.error_outline,
              size: 16,
              color: chordsConfirmed
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 5),
            Text(
              chordsConfirmed
                  ? 'Гармонію підтверджено'
                  : chordsEverConfirmed
                  ? 'Гармонію не підтверджено'
                  : 'Гармонію не обрано',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: chordsConfirmed
                    ? null
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _projectInfoRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(
      children: [
        SizedBox(
          width: 142,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.labelMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

  Chord? get selectedChord {
    final tokens = chordTokens;
    if (tokens.isEmpty) return null;
    final index = selectedChordIndex.clamp(0, tokens.length - 1).toInt();
    return Chord.parse(tokens[index]);
  }

  Widget _workspaceFretboard({required bool expanded}) {
    final chord = selectedChord;
    final fingering = showChordShape && chord != null
        ? chord.shapes.first
        : null;
    return FretboardView(
      frets: expanded ? 17 : 12,
      cellWidth: 48 * fretboardZoom,
      cellHeight: 45 * fretboardZoom,
      fitToWidth: true,
      fingering: fingering,
      showAllNotes: !showScaleOnly && !showChordShape,
      showMutedNotes: showScaleOnly || showChordShape,
      mutedMarkers: showChordShape,
      highlightPitchClasses: showChordShape
          ? null
          : showScaleOnly
          ? {
              ...ScaleDefinition.pitchClasses(
                root,
                scale,
                descending: scale == MusicalScale.melodicMinor,
              ),
            }
          : null,
      rootPitchClass: showChordShape ? chord?.root : root,
      controller: expanded ? null : workspaceFretboardScroll,
      onNoteTap: (midi) => unawaited(_auditionFretboardNote(midi)),
    );
  }

  Future<void> _auditionFretboardNote(int midi) async {
    if (!_fretboardSoundEnabled) return;
    try {
      await audio.auditionNote(midi);
    } catch (exception) {
      if (mounted)
        setState(() => _audioError = 'Не вдалося відтворити ноту: $exception');
    }
  }

  Future<void> openFretboardFullscreen() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Гриф'),
            actions: [
              IconButton(
                tooltip: 'Підсвічування гами',
                onPressed: () => setState(() {
                  showScaleOnly = !showScaleOnly;
                  if (showScaleOnly) showChordShape = false;
                }),
                icon: Icon(
                  showScaleOnly ? Icons.filter_alt : Icons.filter_alt_off,
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<int>(
                      value: root,
                      items: List.generate(
                        12,
                        (index) => DropdownMenuItem(
                          value: index,
                          child: Text(roots[index]),
                        ),
                      ),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            root = value;
                            automaticKey = false;
                            scale = _scaleForGenre();
                          });
                        }
                      },
                    ),
                    DropdownButton<MusicalScale>(
                      value: scale,
                      items: MusicalScale.values
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(ScaleDefinition.labels[value]!),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) setState(() => scale = value);
                      },
                    ),
                    FilterChip(
                      label: const Text('Лише ноти гами'),
                      selected: showScaleOnly && !showChordShape,
                      onSelected: (value) => setState(() {
                        showScaleOnly = value;
                        if (value) showChordShape = false;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _workspaceFretboard(expanded: true),
                const SizedBox(height: 8),
                Text(
                  'Натискай на ноти, щоб почути їх. Прокручуй гриф горизонтально.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _harmonyModule() => HarmonyEditor(
    progression: progression,
    chordsConfirmed: chordsConfirmed,
    chordsEverConfirmed: chordsEverConfirmed,
    hasGeneratedHarmony: hasGeneratedHarmony,
    chordTokens: chordTokens,
    selectedChordIndex: selectedChordIndex,
    onChanged: (_) => _markChordsDirty(),
    onSelectChord: (index) => setState(() => selectedChordIndex = index),
    onDeleteChord: (index) {
      final tokens = chordTokens.toList()..removeAt(index);
      progression.text = tokens.join(' ');
      _markChordsDirty();
      setState(() {
        selectedChordIndex = tokens.isEmpty
            ? 0
            : selectedChordIndex.clamp(0, tokens.length - 1).toInt();
      });
    },
    onAddChord: () => chooseChord(),
    onMoveChord: (offset) => _moveChord(selectedChordIndex, offset),
    onEditChord: () => chooseChord(
      replaceIndex: selectedChordIndex.clamp(0, chordTokens.length - 1).toInt(),
    ),
    onConfirm: confirmChords,
    error: error,
    onGenerate: _generateRandomHarmony,
  );

  void _moveFretboardOverlay(
    Offset delta, {
    required double maxLeft,
    required double maxTop,
  }) {
    final current = _fretboardOffset.value;
    final currentLeft = current.dx.clamp(0.0, maxLeft).toDouble();
    final currentTop = current.dy.clamp(0.0, maxTop).toDouble();
    _fretboardOffset.value = Offset(
      (currentLeft + delta.dx).clamp(0.0, maxLeft).toDouble(),
      (currentTop + delta.dy).clamp(0.0, maxTop).toDouble(),
    );
  }

  Widget _fretboardModule({required double maxLeft, required double maxTop}) =>
      FretboardWorkspace(
        chordTokens: chordTokens,
        keyLabel: '${roots[root]} ${minorMode ? 'мінор' : 'мажор'}',
        scale: scale,
        selectedChordIndex: selectedChordIndex,
        fretboardZoom: fretboardZoom,
        canZoomOut: fretboardZoom > .8,
        canZoomIn: fretboardZoom < 1.6,
        soundEnabled: _fretboardSoundEnabled,
        onSoundChanged: (enabled) {
          setState(() => _fretboardSoundEnabled = enabled);
          unawaited(audio.setFretboardAudible(enabled));
        },
        onZoomOut: () => setState(
          () => fretboardZoom = (fretboardZoom - .1).clamp(.8, 1.6).toDouble(),
        ),
        onZoomIn: () => setState(
          () => fretboardZoom = (fretboardZoom + .1).clamp(.8, 1.6).toDouble(),
        ),
        onFullscreen: openFretboardFullscreen,
        onChordChanged: (value) => setState(() => selectedChordIndex = value),
        scrollController: workspaceFretboardScroll,
        fretboard: _workspaceFretboard(expanded: false),
        onDragUpdate: (delta) =>
            _moveFretboardOverlay(delta, maxLeft: maxLeft, maxTop: maxTop),
      );

  Widget _rhythmModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.speed),
      title: const Text('Ритм і характер'),
      subtitle: Text(
        '$bpm BPM · $meter/$meterDenominator · тривалість задається секціями',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      children: [
        Row(
          children: [
            const Expanded(child: Text('Темп')),
            Text('$bpm BPM', style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
        Slider(
          value: bpm.toDouble(),
          min: 40,
          max: 220,
          divisions: 180,
          onChanged: (value) {
            setState(() => bpm = value.round());
            invalidateArrangement();
          },
        ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Розмір'),
            DropdownButton<String>(
              value: '$meter/$meterDenominator',
              items: const [
                DropdownMenuItem(value: '3/4', child: Text('3/4')),
                DropdownMenuItem(value: '4/4', child: Text('4/4')),
                DropdownMenuItem(value: '5/4', child: Text('5/4')),
                DropdownMenuItem(value: '6/4', child: Text('6/4')),
                DropdownMenuItem(value: '7/4', child: Text('7/4')),
                DropdownMenuItem(value: '6/8', child: Text('6/8')),
              ],
              onChanged: (value) {
                if (value == null) return;
                final parts = value.split('/');
                setState(() {
                  meter = int.parse(parts[0]);
                  meterDenominator = int.parse(parts[1]);
                  songSections = _rescaleSectionHarmony();
                });
                invalidateArrangement();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text('Стиль бекінгу'),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in BackingStyle.values)
              ChoiceChip(
                label: Text(switch (option) {
                  BackingStyle.acoustic => 'Акустика',
                  BackingStyle.rock => 'Рок',
                  BackingStyle.ballad => 'Балада',
                  BackingStyle.blues => 'Блюз',
                }),
                selected: style == option,
                onSelected: (_) {
                  setState(() {
                    style = option;
                    scale = _scaleForGenre();
                  });
                  invalidateArrangement();
                },
              ),
          ],
        ),
      ],
    ),
  );

  Widget _keyModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.key),
      title: const Text('Тональність'),
      subtitle: Text('${roots[root]} · ${minorMode ? 'мінор' : 'мажор'}'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Автоматично застосовувати визначену тональність'),
          subtitle: const Text(
            'Це впливає на тоніку й лад генерації, не на показ підказки.',
          ),
          value: automaticKey,
          onChanged: (value) {
            setState(() => automaticKey = value);
            if (value && chordsConfirmed) confirmChords();
            invalidateArrangement();
          },
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: root,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Тоніка'),
                items: List.generate(
                  12,
                  (index) =>
                      DropdownMenuItem(value: index, child: Text(roots[index])),
                ),
                onChanged: automaticKey
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() {
                          root = value;
                          scale = _scaleForGenre();
                        });
                        invalidateArrangement();
                      },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Мажор')),
                  ButtonSegment(value: true, label: Text('Мінор')),
                ],
                selected: {minorMode},
                onSelectionChanged: automaticKey
                    ? null
                    : (selection) {
                        setState(() {
                          minorMode = selection.first;
                          scale = minorMode
                              ? MusicalScale.naturalMinor
                              : MusicalScale.major;
                        });
                        invalidateArrangement();
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Ймовірна тональність',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Switch.adaptive(
              value: showLikelyKey,
              onChanged: (value) => setState(() => showLikelyKey = value),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Opacity(
                opacity: showLikelyKey ? 1 : .38,
                child: Text(
                  keyCandidates.isEmpty
                      ? 'Не визначено'
                      : '${roots[keyCandidates.first.root]} ${keyCandidates.first.mode == MusicalMode.minor ? 'мінор' : 'мажор'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
          ],
        ),
        if (keyCandidates.length > 1 && chordsConfirmed && showLikelyKey)
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Інші варіанти: ${keyCandidates.skip(1).map((key) => '${roots[key.root]} ${key.mode == MusicalMode.minor ? 'мінор' : 'мажор'}').join(' · ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    ),
  );

  Future<void> _runAudioDiagnostics() async {
    Object? failure;
    try {
      await audio.runAudioDiagnostics();
    } catch (exception) {
      failure = exception;
    }
    if (!mounted) return;
    final report = audio.diagnosticReport;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          failure == null ? 'Діагностика аудіо' : 'Помилка діагностики',
        ),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: SelectableText(
              failure == null ? report : '$failure\n\n$report',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(
                  text: failure == null ? report : '$failure\n\n$report',
                ),
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Звіт скопійовано.')),
                );
              }
            },
            child: const Text('Копіювати звіт'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Закрити'),
          ),
        ],
      ),
    );
  }

  Widget _mixerModule() => MixerWorkspace(
    tracks: arrangement?.tracks ?? defaultTracks,
    masterVolume: _masterVolume,
    trackVolumes: trackVolumes,
    muted: muted,
    solo: solo,
    onMasterVolumeChanged: updateMasterVolume,
    onTrackVolumeChanged: updateTrackVolume,
    onTrackVolumeChangeEnd: commitTrackVolumeChange,
    onTrackMixChanged: updateTrackMix,
    onAudioDiagnostic: () => unawaited(_runAudioDiagnostics()),
    soundFontModule: _soundFontModule(),
  );

  Widget _soundFontModule() => ExpansionTile(
    leading: const Icon(Icons.piano),
    title: const Text('Тембри та інструменти'),
    subtitle: Text(soundFontFilename ?? audio.soundFontBank?.name ?? 'GeneralUser GS 2.0.3 · вбудований тембр'),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              soundFontFilename ?? (audio.soundFontBank == null
                  ? 'GeneralUser GS 2.0.3 завантажиться під час першого відтворення'
                  : audio.soundFontBank!.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: loadingSoundFont ? null : importSoundFont,
            icon: loadingSoundFont
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.folder_open),
            label: Text(loadingSoundFont ? 'Завантаження…' : 'Відкрити'),
          ),
          if (soundFontFilename != null)
            IconButton(
              onPressed: clearSoundFont,
              tooltip: 'Вивантажити SoundFont',
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      if (audio.soundFontBank != null) ...[
        const SizedBox(height: 10),
        Text(
          '${audio.soundFontBank!.name} · ${audio.soundFontBank!.presets.length} пресетів',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        for (final track in const [
          (id: 'bass', label: 'Бас'),
          (id: 'harmony', label: 'Гармонія'),
          (id: 'melody', label: 'Мелодія'),
        ])
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DropdownButtonFormField<Preset?>(
              initialValue: selectedPresets[track.id],
              isExpanded: true,
              decoration: InputDecoration(labelText: track.label),
              items: [
                const DropdownMenuItem<Preset?>(
                  value: null,
                  child: Text('Процедурний тембр'),
                ),
                ...audio.soundFontBank!.presets.map(
                  (preset) => DropdownMenuItem<Preset?>(
                    value: preset,
                    child: Text(
                      '${preset.name} · ${preset.program}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (preset) => selectSoundFontPreset(track.id, preset),
            ),
          ),
      ],
    ],
  );

  void _generateRandomHarmony() {
    if (playing) unawaited(stopPlayback());
    final nextSeed = ++_structureSeed;
    final key = KeyContext(
      root: root,
      scale: minorMode ? MusicalScale.naturalMinor : MusicalScale.major,
    );
    final generated = HarmonyProgressionGenerator.generateProcedural(
      key: key,
      seed: nextSeed,
      length: 4,
    );
    progression.text = generated.map((chord) => chord.label).join(' ');
    progression.selection = TextSelection.collapsed(
      offset: progression.text.length,
    );
    setState(() {
      chordsConfirmed = false;
      hasGeneratedHarmony = true;
      selectedChordIndex = 0;
      songSections = _refreshAutomaticSectionHarmony();
      error = null;
    });
    invalidateArrangement();
  }

  void _generateSongStructure() {
    final progressionChords = chordTokens
        .map(Chord.parse)
        .whereType<Chord>()
        .map((chord) => chord.label)
        .toList(growable: false);
    if (progressionChords.isEmpty) {
      setState(() => error = 'Спочатку додай хоча б один коректний акорд.');
      return;
    }
    final nextSeed = ++_structureSeed;
    final generated = SongStructureGenerator.generate(
      chords: progressionChords,
      seed: nextSeed,
      ticksPerBar: defaultTicksPerQuarter * 4 * meter ~/ meterDenominator,
    );
    unawaited(stopPlayback());
    setState(() {
      songSections = generated;
      backingProject = null;
      if (arrangement != null) arrangementDirty = true;
      error = null;
    });
  }

  Widget _songStructureOverview() => ValueListenableBuilder<bool>(
    valueListenable: _playingState,
    builder: (context, isPlaying, _) => SongStructureTimeline(
      sections: songSections,
      bpm: bpm,
      playheadPosition: _playheadPosition,
      playing: isPlaying,
      ticksPerBar: defaultTicksPerQuarter * 4 * meter ~/ meterDenominator,
      onAdd: _addSongSection,
      onGenerate: _generateSongStructure,
      onEdit: _editSongSection,
      onRemove: _removeSongSection,
      onMove: _moveSongSection,
    ),
  );

  Widget _arrangementOverview({String title = 'ПОВНА ЗВУКОВА ДОРІЖКА'}) =>
      ArrangementTimeline(
        title: title,
        arrangement: arrangement,
        sections: arrangement == null || backingProject != null
            ? songSections
            : const <SongSection>[],
        chordTokens: chordTokens,
        meter: meter,
        meterDenominator: meterDenominator,
        chordsConfirmed: chordsConfirmed,
        arrangementDirty: arrangementDirty,
        playheadPosition: _playheadPosition,
        onSeek: _seekToTick,
        defaultTracks: defaultTracks,
        trackColor: _trackColor,
      );

  Color _trackColor(ArrangementTrackKind kind) => switch (kind) {
    ArrangementTrackKind.percussion => const Color(0xffd49b68),
    ArrangementTrackKind.bass => const Color(0xff7ea9d8),
    ArrangementTrackKind.chords => const Color(0xff8fbf9c),
    ArrangementTrackKind.melody => const Color(0xffbd9bd8),
    ArrangementTrackKind.other => Colors.grey,
  };

  Widget _eventEditorModule() => ArrangementEventsPanel(
    arrangement: arrangement,
    onAdd: () => _editArrangementNote(),
    onEdit: (note) => _editArrangementNote(note),
    onDelete: _deleteArrangementNote,
    midiName: _midiName,
  );

  Widget _savedModule() => BackingLibraryPanel(
    loading: loadingSavedArrangements,
    savedArrangements: savedArrangements,
    currentArrangementId: arrangement?.id,
    canCopy: arrangement != null && !arrangementDirty,
    onRestore: _restoreArrangement,
    onDelete: _deleteSavedArrangement,
    onCopy: _copyArrangementSequence,
    onImport: _importArrangementSequence,
  );

  Widget _transportProgress(
    MusicArrangement? current,
    bool canPlay,
  ) => ValueListenableBuilder<int>(
    valueListenable: _playheadPosition,
    builder: (context, tick, _) {
      if (current == null) {
        return const Text('Підтверди акорди, щоб створити бекінг.');
      }
      final progress =
          ((tick - current.loopStartTick) /
                  (current.loopEndTick - current.loopStartTick))
              .clamp(0.0, 1.0)
              .toDouble();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            arrangementDirty
                ? 'Параметри змінені · потрібне оновлення'
                : '${current.name} · ${_formatDuration(current.durationSeconds)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 4),
          if (songSections.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 1),
              child: Row(
                children: [
                  for (final section in songSections)
                    Expanded(
                      flex: section.segments
                          .fold<int>(
                            0,
                            (sum, segment) => sum + segment.durationBars,
                          )
                          .clamp(1, 128)
                          .toInt(),
                      child: Tooltip(
                        message: section.name,
                        child: Container(
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .62),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
            ),
            child: Slider(
              key: const ValueKey('transport-seek-slider'),
              value: canPlay ? progress : 0,
              min: 0,
              max: 1,
              onChanged: canPlay
                  ? (value) {
                      final target = _tickFromProgress(current, value);
                      _seeking = true;
                      resumeTick = target;
                      playheadTick = target;
                      _playheadPosition.value = target;
                    }
                  : null,
              onChangeEnd: canPlay
                  ? (value) => unawaited(
                      _seekToTick(_tickFromProgress(current, value)),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '${_formatDuration((tick - current.loopStartTick) * 60 / (current.ticksPerQuarter * current.bpm))} · ${current.bpm} BPM · ${current.meterNumerator}/${current.meterDenominator}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      );
    },
  );

  Widget _transportDock() {
    final current = arrangement;
    final canPlay = current != null && !arrangementDirty;
    final playButton = ValueListenableBuilder<bool>(
      valueListenable: _playingState,
      builder: (context, isPlaying, _) => IconButton.filled(
        tooltip: isPlaying ? 'Пауза' : 'Відтворити',
        onPressed: canPlay ? togglePlayback : null,
        icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
      ),
    );
    final stopButton = IconButton(
      tooltip: 'Зупинити',
      onPressed: canPlay ? stopPlayback : null,
      icon: const Icon(Icons.stop),
    );
    final loopControl = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Loop', style: TextStyle(fontSize: 12)),
        Switch(value: looping, onChanged: updateLooping),
      ],
    );
    final saveButton = current != null && !arrangementDirty
        ? IconButton(
            tooltip: 'Зберегти бекінг',
            onPressed: arrangement == null || arrangementDirty
                ? null
                : _saveCurrentArrangement,
            icon: const Icon(Icons.save_outlined),
          )
        : const SizedBox.shrink();
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 720) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          playButton,
                          stopButton,
                          const SizedBox(width: 8),
                          Expanded(child: _transportProgress(current, canPlay)),
                        ],
                      ),
                      const Divider(height: 12),
                      Row(children: [loopControl, const Spacer(), saveButton]),
                    ],
                  ),
                );
              }
              return Row(
                children: [
                  playButton,
                  stopButton,
                  const SizedBox(width: 8),
                  Expanded(child: _transportProgress(current, canPlay)),
                  const SizedBox(width: 10),
                  loopControl,
                  const SizedBox(width: 8),
                  saveButton,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
  Future<void> regeneratePart(String trackId) async {
    final current = arrangement;
    final project = backingProject;
    if (current == null ||
        project == null ||
        !_generatedTrackIds.contains(trackId) ||
        !current.tracks.any((track) => track.id == trackId)) {
      return;
    }
    await stopPlayback();
    if (!mounted) return;
    setState(() {
      generating = true;
      error = null;
    });
    try {
      final fallbackChords = BackingTrackEngine.parseProgression(
        progression.text,
      );
      if (fallbackChords.isEmpty) {
        throw StateError('Немає акордів для перегенерації.');
      }

      final rerollNonce = ++_partSeed;
      final updatedSections = [
        for (final section in project.sections)
          SongSection(
            id: section.id,
            name: section.name,
            role: section.role,
            profile: section.profile,
            segments: [
              for (final segment in section.segments)
                _segmentWithRerolledPart(
                  segment,
                  project.seed,
                  trackId,
                  rerollNonce,
                  project.generatorVersion,
                ),
            ],
          ),
      ];

      final allPartNotes = <ArrangementNote>[];
      var offset = 0;
      for (final section in updatedSections) {
        for (final segment in section.segments) {
          final segmentChords = <Chord>[];
          for (var bar = 0; bar < segment.durationBars; bar++) {
            final tick = bar * current.ticksPerBar;
            HarmonyEvent? event;
            for (final candidate in segment.harmony) {
              if (candidate.startTick <= tick &&
                  candidate.startTick + candidate.durationTicks > tick) {
                event = candidate;
                break;
              }
            }
            final chord = event == null ? null : Chord.parse(event.chord);
            segmentChords.add(
              chord ?? fallbackChords[bar % fallbackChords.length],
            );
          }
          final generated = GenrePatternGenerator.generate(
            id: 'segment_${segment.id}',
            songId: current.songId,
            name: segment.name,
            chords: segmentChords,
            bpm: current.bpm,
            beatsPerBar: current.meterNumerator,
            meterDenominator: current.meterDenominator,
            barsPerChord: 1,
            style: style,
            keyRoot: current.keyRoot,
            keyMode: current.keyMode,
            keyScale: project.keyContext?.scale ?? _scaleForGenre(),
            profile: section.profile,
            seed: _segmentSeedFor(project.seed, segment.id),
            trackSeeds: {
              for (final state in segment.partStates) state.trackId: state.seed,
            },
          );
          allPartNotes.addAll(
            generated.notes
                .where((note) => note.trackId == trackId)
                .map(
                  (note) => ArrangementNote(
                    id: 'regen_${trackId}_${segment.id}_${note.id}',
                    trackId: note.trackId,
                    startTick: note.startTick + offset,
                    durationTicks: note.durationTicks,
                    midi: note.midi,
                    velocity: note.velocity,
                  ),
                ),
          );
          offset += generated.loopEndTick;
        }
      }

      final updatedNotes = [
        ...current.notes.where((note) => note.trackId != trackId),
        ...allPartNotes,
      ]..sort((a, b) {
          final tick = a.startTick.compareTo(b.startTick);
          if (tick != 0) return tick;
          final track = a.trackId.compareTo(b.trackId);
          return track != 0 ? track : a.id.compareTo(b.id);
        });
      final updated = current.copyWith(notes: updatedNotes);
      if (!updated.isValid) {
        throw StateError('Згенерована партія має некоректну структуру.');
      }
      if (!mounted) return;
      setState(() {
        arrangement = updated;
        songSections = updatedSections;
        backingProject = BackingProject(
          id: project.id,
          name: project.name,
          arrangement: updated,
          sections: List<SongSection>.unmodifiable(updatedSections),
          genrePresetId: project.genrePresetId,
          seed: project.seed,
          generatorVersion: project.generatorVersion,
          keyContext: project.keyContext,
        );
        arrangementDirty = false;
        generating = false;
      });
    } catch (exception) {
      if (mounted) {
        setState(() {
          error = 'Не вдалося перегенерувати партію: $exception';
          generating = false;
        });
      }
    }
  }

  String _midiName(int midi) {
    const names = [
      'C',
      'C#',
      'D',
      'D#',
      'E',
      'F',
      'F#',
      'G',
      'G#',
      'A',
      'A#',
      'B',
    ];
    return '${names[midi % 12]}${midi ~/ 12 - 1}';
  }

  Future<void> _editArrangementNote([ArrangementNote? existing]) async {
    final current = arrangement;
    if (current == null || current.tracks.isEmpty) return;
    final midiController = TextEditingController(
      text: (existing?.midi ?? 60).toString(),
    );
    final startController = TextEditingController(
      text: (existing?.startTick ?? current.loopStartTick).toString(),
    );
    final durationController = TextEditingController(
      text: (existing?.durationTicks ?? 480).toString(),
    );
    final velocityController = TextEditingController(
      text: (existing?.velocity ?? .75).toStringAsFixed(2),
    );
    var selectedTrack = existing?.trackId ?? current.tracks.first.id;
    final edited = await showDialog<ArrangementNote>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(
            existing == null ? 'Додати музичну подію' : 'Редагувати подію',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedTrack,
                  decoration: const InputDecoration(labelText: 'Доріжка'),
                  items: current.tracks
                      .map(
                        (track) => DropdownMenuItem(
                          value: track.id,
                          child: Text(track.name),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      refresh(() => selectedTrack = value ?? selectedTrack),
                ),
                TextField(
                  controller: midiController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'MIDI нота (0–127)',
                  ),
                ),
                TextField(
                  controller: startController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Початок у тіках',
                  ),
                ),
                TextField(
                  controller: durationController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Тривалість у тіках',
                  ),
                ),
                TextField(
                  controller: velocityController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Velocity (0–1)',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Час зберігається в музичних тіках, а не в секундах — зміна BPM не зсуває ноти.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Скасувати'),
            ),
            FilledButton(
              onPressed: () {
                final midi = int.tryParse(midiController.text);
                final start = int.tryParse(startController.text);
                final duration = int.tryParse(durationController.text);
                final velocity = double.tryParse(
                  velocityController.text.replaceAll(',', '.'),
                );
                if (midi == null ||
                    start == null ||
                    duration == null ||
                    velocity == null ||
                    midi < 0 ||
                    midi > 127 ||
                    start < current.loopStartTick ||
                    duration < 1 ||
                    start + duration > current.loopEndTick ||
                    !velocity.isFinite ||
                    velocity < 0 ||
                    velocity > 1) {
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  ArrangementNote(
                    id:
                        existing?.id ??
                        'manual_${DateTime.now().microsecondsSinceEpoch}',
                    trackId: selectedTrack,
                    startTick: start,
                    durationTicks: duration,
                    midi: midi,
                    velocity: velocity,
                  ),
                );
              },
              child: const Text('Застосувати'),
            ),
          ],
        ),
      ),
    );
    midiController.dispose();
    startController.dispose();
    durationController.dispose();
    velocityController.dispose();
    if (edited == null || !mounted) return;
    final notes =
        [...current.notes.where((note) => note.id != edited.id), edited]
          ..sort((a, b) {
            final byTick = a.startTick.compareTo(b.startTick);
            return byTick != 0 ? byTick : a.trackId.compareTo(b.trackId);
          });
    final updated = current.copyWith(notes: notes);
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => arrangement = updated);
    if (wasPlaying) {
      await _restartPlayback(
        updated: updated,
        fromTick: position,
        useLoop: looping,
      );
    }
  }

  Future<void> _deleteArrangementNote(ArrangementNote note) async {
    final current = arrangement;
    if (current == null) return;
    final updated = current.copyWith(
      notes: current.notes.where((item) => item.id != note.id).toList(),
    );
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => arrangement = updated);
    if (wasPlaying) {
      await _restartPlayback(
        updated: updated,
        fromTick: position,
        useLoop: looping,
      );
    }
  }

  int _tickFromProgress(MusicArrangement current, double progress) {
    final fraction = progress.clamp(0.0, 1.0);
    return (current.loopStartTick +
            fraction * (current.loopEndTick - current.loopStartTick))
        .round()
        .clamp(current.loopStartTick, current.loopEndTick - 1)
        .toInt();
  }

  Future<void> _seekToTick(int requestedTick) async {
    final current = arrangement;
    if (current == null || arrangementDirty) return;
    final target = requestedTick
        .clamp(current.loopStartTick, current.loopEndTick - 1)
        .toInt();
    _seeking = false;
    if (playing) {
      await _restartPlayback(
        updated: current,
        fromTick: target,
        useLoop: looping,
      );
    } else {
      setState(() {
        resumeTick = target;
        playheadTick = target;
        _playheadPosition.value = target;
      });
    }
  }

  Future<void> _restartPlayback({
    required MusicArrangement updated,
    required int fromTick,
    required bool useLoop,
  }) async {
    if (!mounted) return;
    _setPlaying(false);
    resumeTick = fromTick;
    playheadTick = fromTick;
    _playheadPosition.value = fromTick;
    _stopPositionUpdates();
    try {
      await audio.start(
        updated,
        looping: useLoop,
        fromTick: fromTick,
        masterVolume: volume,
      );
      if (mounted) {
        setState(() => _audioError = null);
        _setPlaying(audio.isPlaying);
        if (audio.isPlaying) _startPositionUpdates();
      }
    } catch (exception) {
      _stopPositionUpdates();
      if (mounted) {
        setState(() {
          _setPlaying(false);
          _audioError = 'Помилка аудіорушія: $exception';
        });
      }
    }
  }

  Future<void> togglePlayback() async {
    final current = arrangement;
    if (current == null || arrangementDirty) return;
    if (playing) {
      final position = await audio.pause();
      _stopPositionUpdates();
      if (!mounted) return;
      _setPlaying(false);
      resumeTick = position;
      playheadTick = position;
      _playheadPosition.value = position;
      return;
    }
    try {
      final startTick = resumeTick >= current.loopEndTick
          ? current.loopStartTick
          : resumeTick;
      await audio.start(
        current,
        looping: looping,
        fromTick: startTick,
        masterVolume: volume,
      );
      if (mounted) {
        _setPlaying(audio.isPlaying);
        if (audio.isPlaying) _startPositionUpdates();
      }
    } catch (exception) {
      _stopPositionUpdates();
      if (mounted) {
        setState(() => _audioError = 'Помилка аудіорушія: $exception');
      }
    }
  }

  void updateTrackMix(
    String trackId, {
    bool? mute,
    bool? isSolo,
  }) {
    final current = arrangement;
    muted[trackId] = mute ?? muted[trackId] ?? false;
    solo[trackId] = isSolo ?? solo[trackId] ?? false;
    // Muting the currently soloed channel should not leave the whole mix silent.
    if (mute == true && solo[trackId] == true) solo[trackId] = false;
    if (current == null) return;
    final updated = current.copyWith(tracks: _applyMix(current.tracks));
    audio.setTrackMix(updated.tracks);
    arrangement = updated;
  }

  void updateTrackVolume(String trackId, double value) {
    trackVolumes[trackId] = value;
    audio.setTrackVolume(trackId, value);
  }

  Future<void> commitTrackVolumeChange() async {
    final current = arrangement;
    if (current == null) return;
    final updated = current.copyWith(tracks: _applyMix(current.tracks));
    audio.setTrackMix(updated.tracks);
    arrangement = updated;
  }

  Future<void> importSoundFont() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['sf2', 'sf3'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      if (mounted) {
        setState(() => error = 'Не вдалося прочитати файл SoundFont.');
      }
      return;
    }

    await stopPlayback();
    if (!mounted) return;
    setState(() {
      loadingSoundFont = true;
      error = null;
    });
    try {
      await audio.loadSoundFont(bytes);
      if (!mounted) return;
      setState(() {
        soundFontFilename = file.name;
        selectedPresets.clear();
      });
    } catch (exception) {
      if (mounted) {
        setState(() => error = 'Не вдалося завантажити SoundFont: $exception');
      }
    } finally {
      if (mounted) setState(() => loadingSoundFont = false);
    }
  }

  Future<void> selectSoundFontPreset(String trackId, Preset? preset) async {
    if (playing) await stopPlayback();
    audio.setTrackPreset(trackId, preset);
    if (mounted) {
      setState(() => selectedPresets[trackId] = preset);
    }
  }

  Future<void> clearSoundFont() async {
    if (playing) await stopPlayback();
    await audio.clearSoundFont();
    if (mounted) {
      setState(() {
        soundFontFilename = null;
        selectedPresets.clear();
      });
    }
  }

  void updateMasterVolume(double value) {
    volume = value;
    _masterVolume.value = value;
    unawaited(audio.setMasterVolume(value));
  }

  Future<void> updateLooping(bool value) async {
    final wasPlaying = playing;
    final position = wasPlaying ? audio.positionTick : resumeTick;
    setState(() => looping = value);
    if (wasPlaying && arrangement != null) {
      await _restartPlayback(
        updated: arrangement!,
        fromTick: position,
        useLoop: value,
      );
    }
  }

  String _formatDuration(double seconds) {
    final total = seconds.round();
    final minutes = total ~/ 60;
    final remaining = total % 60;
    return '$minutes:${remaining.toString().padLeft(2, '0')}';
  }

  int _workspaceView = 0;
  int _structureSeed = 0;
  final ValueNotifier<Offset> _fretboardOffset = ValueNotifier<Offset>(
    const Offset(12, 12),
  );

  @override
  Widget build(BuildContext context) {
    final panels = switch (_workspaceView) {
      0 => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'timeline',
          title: 'Таймлайн композиції',
          child: _songStructureOverview(),
        ),
      ],
      1 => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'timeline',
          title: 'Повна звукова доріжка',
          child: _arrangementOverview(title: 'ПОВНА ЗВУКОВА ДОРІЖКА'),
        ),
        if (arrangement != null) ...[
          WorkspacePanelSpec(
            id: 'melody',
            title: 'Мелодія · Piano roll',
            child: MelodyPianoRoll(
              arrangement: arrangement,
              onEdit: (note) => _editArrangementNote(note),
            ),
          ),
          WorkspacePanelSpec(
            id: 'events',
            title: 'Музичні події',
            child: _eventEditorModule(),
          ),
        ],
      ],
      _ => <WorkspacePanelSpec>[
        WorkspacePanelSpec(
          id: 'harmony',
          title: 'Гармонія',
          child: _harmonyModule(),
        ),
        WorkspacePanelSpec(
          id: 'tonality',
          title: 'Тональність і гама',
          child: _keyModule(),
        ),
        WorkspacePanelSpec(
          id: 'rhythm',
          title: 'Ритм і характер',
          child: _rhythmModule(),
        ),
        WorkspacePanelSpec(
          id: 'mixer',
          title: 'Мікшер та інструменти',
          child: _mixerModule(),
        ),
        WorkspacePanelSpec(
          id: 'library',
          title: 'Мої бекінги',
          child: _savedModule(),
        ),
      ],
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Backing Studio'),
        actions: [
          if (MediaQuery.sizeOf(context).width < 600)
            PopupMenuButton<int>(
              tooltip: 'Розділи робочого простору',
              initialValue: _workspaceView,
              onSelected: (value) => setState(() => _workspaceView = value),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 0,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.view_timeline),
                    title: Text('Таймлайн сегментів'),
                  ),
                ),
                PopupMenuItem(
                  value: 1,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.graphic_eq),
                    title: Text('Повна звукова доріжка'),
                  ),
                ),
                PopupMenuItem(
                  value: 2,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.tune),
                    title: Text('Інструменти'),
                  ),
                ),
              ],
              icon: const Icon(Icons.more_horiz),
            )
          else ...[
            IconButton(
              tooltip: 'Таймлайн сегментів',
              onPressed: () => setState(() => _workspaceView = 0),
              icon: Icon(
                Icons.view_timeline,
                color: _workspaceView == 0
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            IconButton(
              tooltip: 'Повна звукова доріжка',
              onPressed: () => setState(() => _workspaceView = 1),
              icon: Icon(
                Icons.graphic_eq,
                color: _workspaceView == 1
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            IconButton(
              tooltip: 'Інструменти',
              onPressed: () => setState(() => _workspaceView = 2),
              icon: Icon(
                Icons.tune,
                color: _workspaceView == 2
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: VerticalDivider(width: 1),
            ),
          ],
          IconButton(
            key: const ValueKey('toggle-fretboard-visibility'),
            tooltip: _showFretboard ? 'Приховати гриф' : 'Показати гриф',
            onPressed: () => setState(() => _showFretboard = !_showFretboard),
            icon: Icon(
              _showFretboard ? Icons.visibility : Icons.visibility_off,
              color: _showFretboard
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final maxOverlayWidth = constraints.maxWidth
              .clamp(1.0, 640.0)
              .toDouble();
          final minOverlayWidth = maxOverlayWidth < 280
              ? maxOverlayWidth
              : 280.0;
          final baseOverlayWidth = (constraints.maxWidth * .82)
              .clamp(
                minOverlayWidth,
                maxOverlayWidth < 560 ? maxOverlayWidth : 560.0,
              )
              .toDouble();
          final overlayWidth = (baseOverlayWidth * fretboardZoom)
              .clamp(minOverlayWidth, maxOverlayWidth)
              .toDouble();
          // The fretboard itself uses 45 * zoom logical pixels per string.
          // Keep its real content height instead of estimating it from the
          // narrower note-cell width; the scroll view below handles short
          // viewports without a RenderFlex overflow.
          final desiredOverlayHeight = 124 + 45 * fretboardZoom * 6;
          // During browser tab switches the viewport can briefly report a
          // zero/tiny height. Never pass an inverted range to num.clamp().
          final overlayHeight = constraints.maxHeight <= 1.0
              ? constraints.maxHeight
              : desiredOverlayHeight
                    .clamp(1.0, constraints.maxHeight)
                    .toDouble();
          final maxLeft = (constraints.maxWidth - overlayWidth)
              .clamp(0.0, double.infinity)
              .toDouble();
          final maxTop = (constraints.maxHeight - overlayHeight)
              .clamp(0.0, double.infinity)
              .toDouble();
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _audioFailureBanner(),
                            _workspaceIntro(),
                            if (_workspaceView == 0) _generationPanel(),
                            ModularWorkspace(panels: panels),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_showFretboard)
                Positioned.fill(
                  child: ValueListenableBuilder<Offset>(
                    valueListenable: _fretboardOffset,
                    child: RepaintBoundary(
                      child: Material(
                        elevation: 18,
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: _fretboardModule(
                          maxLeft: maxLeft,
                          maxTop: maxTop,
                        ),
                      ),
                    ),
                    builder: (context, offset, child) => Transform.translate(
                      offset: Offset(
                        offset.dx.clamp(0.0, maxLeft).toDouble(),
                        offset.dy.clamp(0.0, maxTop).toDouble(),
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: overlayWidth,
                          height: overlayHeight,
                          child: SingleChildScrollView(child: child),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: _transportDock(),
    );
  }

  Widget _audioFailureBanner() {
    final message = _audioError;
    if (message == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Аудіорушій не готовий',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(
              message,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => unawaited(_runAudioDiagnostics()),
                icon: const Icon(Icons.bug_report_outlined),
                label: const Text('Зібрати звіт'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _generationPanel() => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ГЕНЕРАЦІЯ БЕКІНГУ',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: .8,
                ),
              ),
              SizedBox(height: 3),
              Text('Створи або онови музичну основу композиції.'),
            ],
          ),
          FilledButton.icon(
            onPressed: generating || !chordsConfirmed ? null : generate,
            icon: generating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: Text(
              generating
                  ? 'Створення…'
                  : arrangement == null
                  ? 'Створити бекінг'
                  : 'Оновити бекінг',
            ),
          ),
          if (arrangement != null)
            for (final part in const [
              (id: 'melody', label: 'Мелодія'),
              (id: 'bass', label: 'Бас'),
              (id: 'harmony', label: 'Гармонія'),
              (id: 'percussion', label: 'Ударні'),
            ])
              OutlinedButton.icon(
                onPressed:
                    generating || arrangementDirty || backingProject == null
                    ? null
                    : () => regeneratePart(part.id),
                icon: const Icon(Icons.refresh, size: 16),
                label: Text('Оновити ${part.label}'),
              ),
        ],
      ),
    ),
  );

  Widget _workspaceIntro() => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.graphic_eq,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'МУЗИЧНИЙ ПРОЄКТ',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: arrangement == null
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : arrangementDirty
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                arrangement == null
                    ? 'Не створено'
                    : arrangementDirty
                    ? 'Є зміни'
                    : 'Готовий',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _projectInfoRow('Жанр', switch (style) {
          BackingStyle.acoustic => 'Акустика',
          BackingStyle.rock => 'Рок',
          BackingStyle.ballad => 'Балада',
          BackingStyle.blues => 'Блюз',
        }),
        _projectInfoRow(
          'Тональність',
          '${roots[root]} ${minorMode ? 'мінор' : 'мажор'}',
        ),
        _projectInfoRow('Кількість акордів', '${projectChordTokens.length}'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 142,
              child: Text(
                'Які акорди',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            if (!chordsConfirmed)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Icon(
                  Icons.error_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            Expanded(
              child: Text(
                projectChordTokens.isEmpty
                    ? 'Не задано'
                    : projectChordTokens.join('  ·  '),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: chordsConfirmed
                      ? null
                      : Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
                softWrap: true,
              ),
            ),
          ],
        ),
        _projectInfoRow('BPM', '$bpm'),
        _projectInfoRow('Розмір', '$meter/$meterDenominator'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 142,
              child: Text(
                'Розбиття на сегменти',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final section in songSections)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            section.name,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(
              chordsConfirmed ? Icons.check_circle : Icons.error_outline,
              size: 16,
              color: chordsConfirmed
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 5),
            Text(
              chordsConfirmed
                  ? 'Гармонію підтверджено'
                  : chordsEverConfirmed
                  ? 'Гармонію не підтверджено'
                  : 'Гармонію не обрано',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: chordsConfirmed
                    ? null
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _projectInfoRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(
      children: [
        SizedBox(
          width: 142,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.labelMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

  Chord? get selectedChord {
    final tokens = chordTokens;
    if (tokens.isEmpty) return null;
    final index = selectedChordIndex.clamp(0, tokens.length - 1).toInt();
    return Chord.parse(tokens[index]);
  }

  Widget _workspaceFretboard({required bool expanded}) {
    final chord = selectedChord;
    final fingering = showChordShape && chord != null
        ? chord.shapes.first
        : null;
    return FretboardView(
      frets: expanded ? 17 : 12,
      cellWidth: 48 * fretboardZoom,
      cellHeight: 45 * fretboardZoom,
      fitToWidth: true,
      fingering: fingering,
      showAllNotes: !showScaleOnly && !showChordShape,
      showMutedNotes: showScaleOnly || showChordShape,
      mutedMarkers: showChordShape,
      highlightPitchClasses: showChordShape
          ? null
          : showScaleOnly
          ? {
              ...ScaleDefinition.pitchClasses(
                root,
                scale,
                descending: scale == MusicalScale.melodicMinor,
              ),
            }
          : null,
      rootPitchClass: showChordShape ? chord?.root : root,
      controller: expanded ? null : workspaceFretboardScroll,
      onNoteTap: (midi) => unawaited(_auditionFretboardNote(midi)),
    );
  }

  Future<void> _auditionFretboardNote(int midi) async {
    if (!_fretboardSoundEnabled) return;
    try {
      await audio.auditionNote(midi);
    } catch (exception) {
      if (mounted)
        setState(() => _audioError = 'Не вдалося відтворити ноту: $exception');
    }
  }

  Future<void> openFretboardFullscreen() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Гриф'),
            actions: [
              IconButton(
                tooltip: 'Підсвічування гами',
                onPressed: () => setState(() {
                  showScaleOnly = !showScaleOnly;
                  if (showScaleOnly) showChordShape = false;
                }),
                icon: Icon(
                  showScaleOnly ? Icons.filter_alt : Icons.filter_alt_off,
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<int>(
                      value: root,
                      items: List.generate(
                        12,
                        (index) => DropdownMenuItem(
                          value: index,
                          child: Text(roots[index]),
                        ),
                      ),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            root = value;
                            automaticKey = false;
                            scale = _scaleForGenre();
                          });
                        }
                      },
                    ),
                    DropdownButton<MusicalScale>(
                      value: scale,
                      items: MusicalScale.values
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(ScaleDefinition.labels[value]!),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) setState(() => scale = value);
                      },
                    ),
                    FilterChip(
                      label: const Text('Лише ноти гами'),
                      selected: showScaleOnly && !showChordShape,
                      onSelected: (value) => setState(() {
                        showScaleOnly = value;
                        if (value) showChordShape = false;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _workspaceFretboard(expanded: true),
                const SizedBox(height: 8),
                Text(
                  'Натискай на ноти, щоб почути їх. Прокручуй гриф горизонтально.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _harmonyModule() => HarmonyEditor(
    progression: progression,
    chordsConfirmed: chordsConfirmed,
    chordsEverConfirmed: chordsEverConfirmed,
    hasGeneratedHarmony: hasGeneratedHarmony,
    chordTokens: chordTokens,
    selectedChordIndex: selectedChordIndex,
    onChanged: (_) => _markChordsDirty(),
    onSelectChord: (index) => setState(() => selectedChordIndex = index),
    onDeleteChord: (index) {
      final tokens = chordTokens.toList()..removeAt(index);
      progression.text = tokens.join(' ');
      _markChordsDirty();
      setState(() {
        selectedChordIndex = tokens.isEmpty
            ? 0
            : selectedChordIndex.clamp(0, tokens.length - 1).toInt();
      });
    },
    onAddChord: () => chooseChord(),
    onMoveChord: (offset) => _moveChord(selectedChordIndex, offset),
    onEditChord: () => chooseChord(
      replaceIndex: selectedChordIndex.clamp(0, chordTokens.length - 1).toInt(),
    ),
    onConfirm: confirmChords,
    error: error,
    onGenerate: _generateRandomHarmony,
  );

  void _moveFretboardOverlay(
    Offset delta, {
    required double maxLeft,
    required double maxTop,
  }) {
    final current = _fretboardOffset.value;
    final currentLeft = current.dx.clamp(0.0, maxLeft).toDouble();
    final currentTop = current.dy.clamp(0.0, maxTop).toDouble();
    _fretboardOffset.value = Offset(
      (currentLeft + delta.dx).clamp(0.0, maxLeft).toDouble(),
      (currentTop + delta.dy).clamp(0.0, maxTop).toDouble(),
    );
  }

  Widget _fretboardModule({required double maxLeft, required double maxTop}) =>
      FretboardWorkspace(
        chordTokens: chordTokens,
        keyLabel: '${roots[root]} ${minorMode ? 'мінор' : 'мажор'}',
        scale: scale,
        selectedChordIndex: selectedChordIndex,
        fretboardZoom: fretboardZoom,
        canZoomOut: fretboardZoom > .8,
        canZoomIn: fretboardZoom < 1.6,
        soundEnabled: _fretboardSoundEnabled,
        onSoundChanged: (enabled) {
          setState(() => _fretboardSoundEnabled = enabled);
          unawaited(audio.setFretboardAudible(enabled));
        },
        onZoomOut: () => setState(
          () => fretboardZoom = (fretboardZoom - .1).clamp(.8, 1.6).toDouble(),
        ),
        onZoomIn: () => setState(
          () => fretboardZoom = (fretboardZoom + .1).clamp(.8, 1.6).toDouble(),
        ),
        onFullscreen: openFretboardFullscreen,
        onChordChanged: (value) => setState(() => selectedChordIndex = value),
        scrollController: workspaceFretboardScroll,
        fretboard: _workspaceFretboard(expanded: false),
        onDragUpdate: (delta) =>
            _moveFretboardOverlay(delta, maxLeft: maxLeft, maxTop: maxTop),
      );

  Widget _rhythmModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.speed),
      title: const Text('Ритм і характер'),
      subtitle: Text(
        '$bpm BPM · $meter/$meterDenominator · тривалість задається секціями',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      children: [
        Row(
          children: [
            const Expanded(child: Text('Темп')),
            Text('$bpm BPM', style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
        Slider(
          value: bpm.toDouble(),
          min: 40,
          max: 220,
          divisions: 180,
          onChanged: (value) {
            setState(() => bpm = value.round());
            invalidateArrangement();
          },
        ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Розмір'),
            DropdownButton<String>(
              value: '$meter/$meterDenominator',
              items: const [
                DropdownMenuItem(value: '3/4', child: Text('3/4')),
                DropdownMenuItem(value: '4/4', child: Text('4/4')),
                DropdownMenuItem(value: '5/4', child: Text('5/4')),
                DropdownMenuItem(value: '6/4', child: Text('6/4')),
                DropdownMenuItem(value: '7/4', child: Text('7/4')),
                DropdownMenuItem(value: '6/8', child: Text('6/8')),
              ],
              onChanged: (value) {
                if (value == null) return;
                final parts = value.split('/');
                setState(() {
                  meter = int.parse(parts[0]);
                  meterDenominator = int.parse(parts[1]);
                  songSections = _rescaleSectionHarmony();
                });
                invalidateArrangement();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text('Стиль бекінгу'),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in BackingStyle.values)
              ChoiceChip(
                label: Text(switch (option) {
                  BackingStyle.acoustic => 'Акустика',
                  BackingStyle.rock => 'Рок',
                  BackingStyle.ballad => 'Балада',
                  BackingStyle.blues => 'Блюз',
                }),
                selected: style == option,
                onSelected: (_) {
                  setState(() {
                    style = option;
                    scale = _scaleForGenre();
                  });
                  invalidateArrangement();
                },
              ),
          ],
        ),
      ],
    ),
  );

  Widget _keyModule({bool expanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      initiallyExpanded: expanded,
      leading: const Icon(Icons.key),
      title: const Text('Тональність'),
      subtitle: Text('${roots[root]} · ${minorMode ? 'мінор' : 'мажор'}'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Автоматично застосовувати визначену тональність'),
          subtitle: const Text(
            'Це впливає на тоніку й лад генерації, не на показ підказки.',
          ),
          value: automaticKey,
          onChanged: (value) {
            setState(() => automaticKey = value);
            if (value && chordsConfirmed) confirmChords();
            invalidateArrangement();
          },
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: root,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Тоніка'),
                items: List.generate(
                  12,
                  (index) =>
                      DropdownMenuItem(value: index, child: Text(roots[index])),
                ),
                onChanged: automaticKey
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() {
                          root = value;
                          scale = _scaleForGenre();
                        });
                        invalidateArrangement();
                      },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Мажор')),
                  ButtonSegment(value: true, label: Text('Мінор')),
                ],
                selected: {minorMode},
                onSelectionChanged: automaticKey
                    ? null
                    : (selection) {
                        setState(() {
                          minorMode = selection.first;
                          scale = minorMode
                              ? MusicalScale.naturalMinor
                              : MusicalScale.major;
                        });
                        invalidateArrangement();
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Ймовірна тональність',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Switch.adaptive(
              value: showLikelyKey,
              onChanged: (value) => setState(() => showLikelyKey = value),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Opacity(
                opacity: showLikelyKey ? 1 : .38,
                child: Text(
                  keyCandidates.isEmpty
                      ? 'Не визначено'
                      : '${roots[keyCandidates.first.root]} ${keyCandidates.first.mode == MusicalMode.minor ? 'мінор' : 'мажор'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
          ],
        ),
        if (keyCandidates.length > 1 && chordsConfirmed && showLikelyKey)
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Інші варіанти: ${keyCandidates.skip(1).map((key) => '${roots[key.root]} ${key.mode == MusicalMode.minor ? 'мінор' : 'мажор'}').join(' · ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    ),
  );

  Future<void> _runAudioDiagnostics() async {
    Object? failure;
    try {
      await audio.runAudioDiagnostics();
    } catch (exception) {
      failure = exception;
    }
    if (!mounted) return;
    final report = audio.diagnosticReport;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          failure == null ? 'Діагностика аудіо' : 'Помилка діагностики',
        ),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: SelectableText(
              failure == null ? report : '$failure\n\n$report',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(
                  text: failure == null ? report : '$failure\n\n$report',
                ),
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Звіт скопійовано.')),
                );
              }
            },
            child: const Text('Копіювати звіт'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Закрити'),
          ),
        ],
      ),
    );
  }

  Widget _mixerModule() => MixerWorkspace(
    tracks: arrangement?.tracks ?? defaultTracks,
    masterVolume: _masterVolume,
    trackVolumes: trackVolumes,
    muted: muted,
    solo: solo,
    onMasterVolumeChanged: updateMasterVolume,
    onTrackVolumeChanged: updateTrackVolume,
    onTrackVolumeChangeEnd: commitTrackVolumeChange,
    onTrackMixChanged: updateTrackMix,
    onAudioDiagnostic: () => unawaited(_runAudioDiagnostics()),
    soundFontModule: _soundFontModule(),
  );

  Widget _soundFontModule() => ExpansionTile(
    leading: const Icon(Icons.piano),
    title: const Text('Тембри та інструменти'),
    subtitle: Text(soundFontFilename ?? audio.soundFontBank?.name ?? 'GeneralUser GS 2.0.3 · вбудований тембр'),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              soundFontFilename ?? (audio.soundFontBank == null
                  ? 'GeneralUser GS 2.0.3 завантажиться під час першого відтворення'
                  : audio.soundFontBank!.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: loadingSoundFont ? null : importSoundFont,
            icon: loadingSoundFont
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.folder_open),
            label: Text(loadingSoundFont ? 'Завантаження…' : 'Відкрити'),
          ),
          if (soundFontFilename != null)
            IconButton(
              onPressed: clearSoundFont,
              tooltip: 'Вивантажити SoundFont',
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      if (audio.soundFontBank != null) ...[
        const SizedBox(height: 10),
        Text(
          '${audio.soundFontBank!.name} · ${audio.soundFontBank!.presets.length} пресетів',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        for (final track in const [
          (id: 'bass', label: 'Бас'),
          (id: 'harmony', label: 'Гармонія'),
          (id: 'melody', label: 'Мелодія'),
        ])
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DropdownButtonFormField<Preset?>(
              initialValue: selectedPresets[track.id],
              isExpanded: true,
              decoration: InputDecoration(labelText: track.label),
              items: [
                const DropdownMenuItem<Preset?>(
                  value: null,
                  child: Text('Процедурний тембр'),
                ),
                ...audio.soundFontBank!.presets.map(
                  (preset) => DropdownMenuItem<Preset?>(
                    value: preset,
                    child: Text(
                      '${preset.name} · ${preset.program}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (preset) => selectSoundFontPreset(track.id, preset),
            ),
          ),
      ],
    ],
  );

  void _generateRandomHarmony() {
    if (playing) unawaited(stopPlayback());
    final nextSeed = ++_structureSeed;
    final key = KeyContext(
      root: root,
      scale: minorMode ? MusicalScale.naturalMinor : MusicalScale.major,
    );
    final generated = HarmonyProgressionGenerator.generateProcedural(
      key: key,
      seed: nextSeed,
      length: 4,
    );
    progression.text = generated.map((chord) => chord.label).join(' ');
    progression.selection = TextSelection.collapsed(
      offset: progression.text.length,
    );
    setState(() {
      chordsConfirmed = false;
      hasGeneratedHarmony = true;
      selectedChordIndex = 0;
      songSections = _refreshAutomaticSectionHarmony();
      error = null;
    });
    invalidateArrangement();
  }

  void _generateSongStructure() {
    final progressionChords = chordTokens
        .map(Chord.parse)
        .whereType<Chord>()
        .map((chord) => chord.label)
        .toList(growable: false);
    if (progressionChords.isEmpty) {
      setState(() => error = 'Спочатку додай хоча б один коректний акорд.');
      return;
    }
    final nextSeed = ++_structureSeed;
    final generated = SongStructureGenerator.generate(
      chords: progressionChords,
      seed: nextSeed,
      ticksPerBar: defaultTicksPerQuarter * 4 * meter ~/ meterDenominator,
    );
    unawaited(stopPlayback());
    setState(() {
      songSections = generated;
      backingProject = null;
      if (arrangement != null) arrangementDirty = true;
      error = null;
    });
  }

  Widget _songStructureOverview() => ValueListenableBuilder<bool>(
    valueListenable: _playingState,
    builder: (context, isPlaying, _) => SongStructureTimeline(
      sections: songSections,
      bpm: bpm,
      playheadPosition: _playheadPosition,
      playing: isPlaying,
      ticksPerBar: defaultTicksPerQuarter * 4 * meter ~/ meterDenominator,
      onAdd: _addSongSection,
      onGenerate: _generateSongStructure,
      onEdit: _editSongSection,
      onRemove: _removeSongSection,
      onMove: _moveSongSection,
    ),
  );

  Widget _arrangementOverview({String title = 'ПОВНА ЗВУКОВА ДОРІЖКА'}) =>
      ArrangementTimeline(
        title: title,
        arrangement: arrangement,
        sections: arrangement == null || backingProject != null
            ? songSections
            : const <SongSection>[],
        chordTokens: chordTokens,
        meter: meter,
        meterDenominator: meterDenominator,
        chordsConfirmed: chordsConfirmed,
        arrangementDirty: arrangementDirty,
        playheadPosition: _playheadPosition,
        onSeek: _seekToTick,
        defaultTracks: defaultTracks,
        trackColor: _trackColor,
      );

  Color _trackColor(ArrangementTrackKind kind) => switch (kind) {
    ArrangementTrackKind.percussion => const Color(0xffd49b68),
    ArrangementTrackKind.bass => const Color(0xff7ea9d8),
    ArrangementTrackKind.chords => const Color(0xff8fbf9c),
    ArrangementTrackKind.melody => const Color(0xffbd9bd8),
    ArrangementTrackKind.other => Colors.grey,
  };

  Widget _eventEditorModule() => ArrangementEventsPanel(
    arrangement: arrangement,
    onAdd: () => _editArrangementNote(),
    onEdit: (note) => _editArrangementNote(note),
    onDelete: _deleteArrangementNote,
    midiName: _midiName,
  );

  Widget _savedModule() => BackingLibraryPanel(
    loading: loadingSavedArrangements,
    savedArrangements: savedArrangements,
    currentArrangementId: arrangement?.id,
    canCopy: arrangement != null && !arrangementDirty,
    onRestore: _restoreArrangement,
    onDelete: _deleteSavedArrangement,
    onCopy: _copyArrangementSequence,
    onImport: _importArrangementSequence,
  );

  Widget _transportProgress(
    MusicArrangement? current,
    bool canPlay,
  ) => ValueListenableBuilder<int>(
    valueListenable: _playheadPosition,
    builder: (context, tick, _) {
      if (current == null) {
        return const Text('Підтверди акорди, щоб створити бекінг.');
      }
      final progress =
          ((tick - current.loopStartTick) /
                  (current.loopEndTick - current.loopStartTick))
              .clamp(0.0, 1.0)
              .toDouble();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            arrangementDirty
                ? 'Параметри змінені · потрібне оновлення'
                : '${current.name} · ${_formatDuration(current.durationSeconds)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 4),
          if (songSections.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 1),
              child: Row(
                children: [
                  for (final section in songSections)
                    Expanded(
                      flex: section.segments
                          .fold<int>(
                            0,
                            (sum, segment) => sum + segment.durationBars,
                          )
                          .clamp(1, 128)
                          .toInt(),
                      child: Tooltip(
                        message: section.name,
                        child: Container(
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .62),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
            ),
            child: Slider(
              key: const ValueKey('transport-seek-slider'),
              value: canPlay ? progress : 0,
              min: 0,
              max: 1,
              onChanged: canPlay
                  ? (value) {
                      final target = _tickFromProgress(current, value);
                      _seeking = true;
                      resumeTick = target;
                      playheadTick = target;
                      _playheadPosition.value = target;
                    }
                  : null,
              onChangeEnd: canPlay
                  ? (value) => unawaited(
                      _seekToTick(_tickFromProgress(current, value)),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '${_formatDuration((tick - current.loopStartTick) * 60 / (current.ticksPerQuarter * current.bpm))} · ${current.bpm} BPM · ${current.meterNumerator}/${current.meterDenominator}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      );
    },
  );

  Widget _transportDock() {
    final current = arrangement;
    final canPlay = current != null && !arrangementDirty;
    final playButton = ValueListenableBuilder<bool>(
      valueListenable: _playingState,
      builder: (context, isPlaying, _) => IconButton.filled(
        tooltip: isPlaying ? 'Пауза' : 'Відтворити',
        onPressed: canPlay ? togglePlayback : null,
        icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
      ),
    );
    final stopButton = IconButton(
      tooltip: 'Зупинити',
      onPressed: canPlay ? stopPlayback : null,
      icon: const Icon(Icons.stop),
    );
    final loopControl = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Loop', style: TextStyle(fontSize: 12)),
        Switch(value: looping, onChanged: updateLooping),
      ],
    );
    final saveButton = current != null && !arrangementDirty
        ? IconButton(
            tooltip: 'Зберегти бекінг',
            onPressed: arrangement == null || arrangementDirty
                ? null
                : _saveCurrentArrangement,
            icon: const Icon(Icons.save_outlined),
          )
        : const SizedBox.shrink();
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 720) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          playButton,
                          stopButton,
                          const SizedBox(width: 8),
                          Expanded(child: _transportProgress(current, canPlay)),
                        ],
                      ),
                      const Divider(height: 12),
                      Row(children: [loopControl, const Spacer(), saveButton]),
                    ],
                  ),
                );
              }
              return Row(
                children: [
                  playButton,
                  stopButton,
                  const SizedBox(width: 8),
                  Expanded(child: _transportProgress(current, canPlay)),
                  const SizedBox(width: 10),
                  loopControl,
                  const SizedBox(width: 8),
                  saveButton,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
