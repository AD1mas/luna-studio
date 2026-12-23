part of 'studio.dart';

extension _StudioPageView on _StudioState {
  Widget studio(BuildContext context, double w) {
    if (!ready)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final wide = w >= 900, split = w >= 1100;
    if (songs.isEmpty)
      return Scaffold(
        appBar: AppBar(
          title: const Text('Музична студія'),
          actions: [const ThemeButton()],
          leading: IconButton(
            tooltip: 'Творчий простір',
            icon: const OrbitMark(size: 32),
            onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
          ),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              spacing: 8,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.library_music_outlined,
                  color: context.violet,
                  size: 52,
                ),
                const SizedBox(height: 18),
                Text(
                  blocked
                      ? 'Не вдалося прочитати бібліотеку'
                      : 'На пристрої ще немає пісень',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                if (!blocked) ...[
                  if (vault.uid.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => sync(true),
                      icon: const Icon(Icons.sync),
                      label: const Text('Синхронізувати все'),
                    ),
                  if (lib.tracks.any((t) => t.trash))
                    OutlinedButton.icon(
                      onPressed: openExplorer,
                      icon: const Icon(Icons.restore_from_trash_outlined),
                      label: const Text('Кошик'),
                    ),
                  if (lib.drafts.isNotEmpty)
                    TextButton.icon(
                      onPressed: recover,
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Чернетки'),
                    ),
                  if (kIsWeb)
                    FilledButton.icon(
                      onPressed: () => cloud(false),
                      icon: const Icon(Icons.cloud_download_outlined),
                      label: Text(vault.uid.isEmpty ? 'Увійти' : 'Профіль'),
                    ),
                  OutlinedButton.icon(
                    onPressed: addSong,
                    icon: const Icon(Icons.add),
                    label: const Text('Додати пісню'),
                  ),
                  TextButton.icon(
                    onPressed: () => backup(false),
                    icon: const Icon(Icons.file_upload_outlined),
                    label: const Text('Імпортувати файл'),
                  ),
                ] else
                  const Text('Дані збережено без змін. Перезавантаж сторінку.'),
              ],
            ),
          ),
        ),
      );
    final menu = ActionMenu('Керування піснею', [
      (
        id: 0,
        icon: selected.private
            ? Icons.cloud_outlined
            : Icons.cloud_off_outlined,
        label: selected.private
            ? 'Дозволити синхронізацію'
            : 'Не синхронізувати цю пісню',
      ),
      if (selected.history.isNotEmpty)
        (id: 1, icon: Icons.history, label: 'Попередні версії'),
      if (lib.drafts.isNotEmpty)
        (id: 4, icon: Icons.edit_note, label: 'Чернетки'),
      (id: 2, icon: Icons.delete_outline, label: 'У кошик цього пристрою'),
      (
        id: 3,
        icon: Icons.file_download_outlined,
        label: 'Експортувати композицію',
      ),
      (
        id: 5,
        icon: mobileChordDockVisible
            ? Icons.visibility_off_outlined
            : Icons.visibility_outlined,
        label: mobileChordDockVisible
            ? 'Сховати нижню панель акордів'
            : 'Показати нижню панель акордів',
      ),
    ], action);
    final status = SizedBox(
      width: double.infinity,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          backgroundColor: context.paper,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: selected.private ? null : () => sync(false),
        icon: Icon(
          selected.issue.isNotEmpty ? Icons.sync_problem : Icons.sync,
          color: selected.issue.isNotEmpty ? context.colors.error : context.sea,
        ),
        label: Text(
          stateOf(selected),
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
      ),
    );
    final list = song.chords;
    final chordIndexes = <String, int>{};
    for (var i = 0; i < list.length; i++) {
      chordIndexes.putIfAbsent(list[i].label, () => i);
    }
    final chordSummary = list.isNotEmpty
        ? '   /   ${uniqueChordCountLabel(song.uniqueChordCount)}'
        : '';
    final tools = list.isEmpty || !showChords ? const SizedBox() : lab(list[pos]);
    final header = ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: CustomPaint(
        painter: Dusk(current),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${bpmLabel(song.bpm)}   /   ${song.meterNumerator}/${song.meterDenominator}$chordSummary',
                style: TextStyle(
                  color: accent,
                  fontSize: 11,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                song.title,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: wide ? 38 : 30,
                  fontWeight: FontWeight.w700,
                  shadows: const [Shadow(color: ink, blurRadius: 12)],
                ),
              ),
              const SizedBox(height: 8),
              if (list.isEmpty)
                const Text(
                  'Без акордів',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    shadows: [Shadow(color: ink, blurRadius: 6)],
                  ),
                ),
              if (list.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final entry in chordIndexes.entries)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(entry.key),
                          onPressed: () => hit(entry.value),
                        ),
                    ],
                  ),
                ),
              if (song.rhythmPattern.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    rhythmLabel(song.rhythmType, song.rhythmPattern),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      shadows: [Shadow(color: ink, blurRadius: 6)],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return Scaffold(
      drawer: wide ? null : Drawer(child: library(true)),
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Material(
                color: context.paper,
                child: SizedBox(width: 280, child: library(false)),
              ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ListView(
                      controller: page,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        wide ? 30 : 14,
                        wide ? 30 : 14,
                        wide ? 30 : 14,
                        wide
                            ? (scrollControlsVisible ? 110 : 30)
                            : (showChords
                                      ? mobileChordDockVisible
                                            ? (mobileChordExpanded ? 380 : 150)
                                            : 76
                                      : 30) +
                                  (scrollControlsVisible ? 76 : 0),
                      ),
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (!wide)
                              Builder(
                                builder: (ctx) => IconButton(
                                  tooltip: 'Пісенник',
                                  icon: const Icon(Icons.menu),
                                  onPressed: () =>
                                      Scaffold.of(ctx).openDrawer(),
                                ),
                              ),
                            Row(
                              children: [
                                if (!wide)
                                  IconButton(
                                    tooltip: 'Творчий простір',
                                    icon: const OrbitMark(size: 32),
                                    onPressed: () => Navigator.of(
                                      context,
                                    ).popUntil((r) => r.isFirst),
                                  ),
                                Text(
                                  wide ? 'Музична студія' : 'Luna',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 20,
                                  ),
                                ),
                              ],
                            ),

                            if (wide)
                              Row(
                                children: [SizedBox(width: 320, child: status)],
                              ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (w < 430)
                                  IconButton(
                                    tooltip: 'Редагувати текст',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => edit(false),
                                  )
                                else
                                  TextButton.icon(
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Редагувати'),
                                    onPressed: () => edit(false),
                                  ),
                                const SizedBox(width: 8),
                                menu,
                              ],
                            ),
                          ],
                        ),
                        if (!wide) status,
                        if (!wide) const SizedBox(height: 8),
                        if (blocked)
                          Text(
                            'Локальне сховище недоступне. Збережи копію перед виходом.',
                            style: TextStyle(color: context.colors.error),
                          ),
                        const SizedBox(height: 10),

                        const SizedBox(height: 14),
                        header,
                        const SizedBox(height: 18),
                        if (list.isNotEmpty)
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.icon(
                                onPressed: loop,
                                icon: Icon(
                                  playing && !performanceMode
                                      ? Icons.stop
                                      : Icons.play_arrow,
                                ),
                                label: Text(
                                  playing && !performanceMode ? 'Стоп' : 'Грати',
                                ),
                              ),
                              if (list.isNotEmpty)
                                FilledButton.tonalIcon(
                                  onPressed: togglePerformanceMode,
                                  icon: Icon(
                                    performanceMode
                                        ? Icons.stop_circle_outlined
                                        : Icons.center_focus_strong,
                                  ),
                                  label: Text(
                                    performanceMode
                                        ? 'Зупинити виконання'
                                        : 'Режим виконання',
                                  ),
                                ),
                              ActionChip(
                                avatar: Icon(
                                  showChords
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                ),
                                label: Text(
                                  showChords
                                      ? 'Сховати акорди'
                                      : 'Показати акорди',
                                ),
                                onPressed: () => updateState(() {
                                  showChords = !showChords;
                                  if (!showChords) mobileChordExpanded = false;
                                }),
                              ),
                            ],
                          ),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('Інструменти виконання'),
                          subtitle: const Text(
                            'Темп, метроном, ритм, тональність і звук',
                          ),
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (list.isNotEmpty && showChords)
                                  FilledButton.tonalIcon(
                                    icon: Icon(
                                      lib.muted
                                          ? Icons.volume_off
                                          : Icons.volume_up,
                                    ),
                                    label: Text(
                                      lib.muted
                                          ? 'Звук вимкнено'
                                          : 'Звук акордів',
                                    ),
                                    onPressed: () async {
                                      updateState(() => lib.muted = !lib.muted);
                                      if (lib.muted) {
                                        try {
                                          await player.stop();
                                        } catch (_) {}
                                      }
                                      await save();
                                    },
                                  ),
                                if (showChords && capoOf(song.body) > 0)
                                  Chip(
                                    label: Text('Капо · ${capoOf(song.body)}'),
                                  ),
                                if (list.isNotEmpty && showChords)
                                  step('Тон', song.shift, -12, 12, (v) {
                                    updateState(() => song.shift = v);
                                    save();
                                  }),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    ensurePlaybackBpm(force: true);
                                  },
                                  icon: const Icon(Icons.speed),
                                  label: Text(
                                    practiceBpm == null
                                        ? 'Темп репетиції'
                                        : 'Репетиція · ${practiceBpm} BPM',
                                  ),
                                ),
                                if (song.bpm == null)
                                  OutlinedButton.icon(
                                    onPressed: editSongTempo,
                                    icon: const Icon(Icons.speed),
                                    label: const Text('Задати BPM'),
                                  )
                                else
                                  step('BPM', song.bpm!, 40, 200, (v) {
                                    if (playing) loop();
                                    updateState(() {
                                      song.bpm = v;
                                      practiceBpm = null;
                                    });
                                    if (metronomeOn) startMetronome(v);
                                    save();
                                  }),
                                OutlinedButton.icon(
                                  onPressed: editRhythm,
                                  icon: const Icon(Icons.tune),
                                  label: const Text('Ритм'),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: toggleMetronome,
                                  icon: Icon(
                                    metronomeOn ? Icons.stop : Icons.timer,
                                  ),
                                  label: Text(
                                    metronomeOn
                                        ? 'Стоп метроном'
                                        : 'Метроном',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Зменшити текст',
                              onPressed: textScale <= .75
                                  ? null
                                  : () => updateState(
                                      () => textScale = (textScale - .1)
                                          .clamp(.75, 1.8)
                                          .toDouble(),
                                    ),
                              icon: const Icon(Icons.text_decrease),
                            ),
                            Text('${(textScale * 100).round()}%'),
                            IconButton(
                              tooltip: 'Збільшити текст',
                              onPressed: textScale >= 1.8
                                  ? null
                                  : () => updateState(
                                      () => textScale = (textScale + .1)
                                          .clamp(.75, 1.8)
                                          .toDouble(),
                                    ),
                              icon: const Icon(Icons.text_increase),
                            ),
                            const SizedBox(width: 8),
                            if (!scrollControlsVisible)
                              ActionChip(
                                avatar: const Icon(Icons.vertical_align_bottom),
                                label: const Text('Автопрокручування'),
                                onPressed: toggleAutoScroll,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (split)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: sheet()),
                              const SizedBox(width: 20),
                              SizedBox(width: 410, child: tools),
                            ],
                          )
                        else ...[
                          sheet(),
                          if (wide) ...[const SizedBox(height: 20), tools],
                        ],
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                  if (!wide &&
                      list.isNotEmpty &&
                      showChords &&
                      mobileChordDockVisible)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: scrollControlsVisible ? 82 : 8,
                      child: SafeArea(
                        top: false,
                        child: Material(
                          elevation: 8,
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(18),
                          clipBehavior: Clip.antiAlias,
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 180),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  onTap: () => updateState(
                                    () => mobileChordExpanded =
                                        !mobileChordExpanded,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.music_note),
                                        IconButton(
                                          tooltip: 'Попередній акорд',
                                          onPressed: list.length < 2
                                              ? null
                                              : () => hit(
                                                  (pos - 1 + list.length) %
                                                      list.length,
                                                ),
                                          icon: const Icon(Icons.chevron_left),
                                        ),
                                        Expanded(
                                          child: Text(
                                            'Поточний акорд · ${list[pos.clamp(0, list.length - 1).toInt()].label}',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleMedium,
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Наступний акорд',
                                          onPressed: list.length < 2
                                              ? null
                                              : () => hit((pos + 1) % list.length),
                                          icon: const Icon(Icons.chevron_right),
                                        ),
                                        Icon(
                                          mobileChordExpanded
                                              ? Icons.expand_more
                                              : Icons.expand_less,
                                        ),
                                        IconButton(
                                          tooltip: 'Сховати нижню панель',
                                          onPressed: () => updateState(() {
                                            mobileChordDockVisible = false;
                                            mobileChordExpanded = false;
                                          }),
                                          icon: const Icon(Icons.close),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (mobileChordExpanded)
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight:
                                          MediaQuery.of(context).size.height *
                                          .42,
                                    ),
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        0,
                                        10,
                                        12,
                                      ),
                                      child: tools,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!wide &&
                      list.isNotEmpty &&
                      showChords &&
                      !mobileChordDockVisible)
                    Positioned(
                      right: 12,
                      bottom: scrollControlsVisible ? 82 : 12,
                      child: SafeArea(
                        top: false,
                        child: Material(
                          elevation: 8,
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(24),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () => updateState(
                              () => mobileChordDockVisible = true,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.music_note, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    list[pos.clamp(0, list.length - 1).toInt()].label,
                                    style: Theme.of(context).textTheme.titleSmall,
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.keyboard_arrow_up, size: 18),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (autoScroll || scrollControlsVisible)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: SafeArea(
                        top: false,
                        child: Material(
                          elevation: 8,
                          color: Theme.of(
                            context,
                          ).colorScheme.surface.withValues(alpha: .96),
                          borderRadius: BorderRadius.circular(18),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: autoScroll
                                      ? 'Призупинити автопрокручування'
                                      : 'Продовжити автопрокручування',
                                  onPressed: toggleAutoScroll,
                                  icon: Icon(
                                    autoScroll
                                        ? Icons.pause_circle_filled
                                        : Icons.play_circle_fill,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Повільніше',
                                  onPressed: scrollSpeed <= 1
                                      ? null
                                      : () => updateState(
                                          () => scrollSpeed = (scrollSpeed - 1)
                                              .clamp(1, 60)
                                              .toDouble(),
                                        ),
                                  icon: const Icon(Icons.remove),
                                ),
                                Expanded(
                                  child: AnimatedBuilder(
                                    animation: page,
                                    builder: (context, _) => Slider(
                                      min: 0,
                                      max:
                                          page.hasClients &&
                                              page.position.maxScrollExtent > 0
                                          ? page.position.maxScrollExtent
                                          : 1,
                                      value: page.hasClients
                                          ? page.offset
                                                .clamp(
                                                  0,
                                                  page.position.maxScrollExtent,
                                                )
                                                .toDouble()
                                          : 0,
                                      onChanged: (value) {
                                        if (page.hasClients) page.jumpTo(value);
                                      },
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Швидше',
                                  onPressed: scrollSpeed >= 60
                                      ? null
                                      : () => updateState(
                                          () => scrollSpeed = (scrollSpeed + 1)
                                              .clamp(1, 60)
                                              .toDouble(),
                                        ),
                                  icon: const Icon(Icons.add),
                                ),
                                Text('${scrollSpeed.round()}'),
                                if (!autoScroll)
                                  IconButton(
                                    tooltip: 'Згорнути керування',
                                    onPressed: () => updateState(
                                      () => scrollControlsVisible = false,
                                    ),
                                    icon: const Icon(Icons.expand_more),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
