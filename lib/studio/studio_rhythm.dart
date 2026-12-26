part of 'studio.dart';

extension _StudioRhythm on _StudioState {
  Future<void> editRhythm() async {
    var globalType = song.rhythmType;
    var globalPattern = song.rhythmPattern.isEmpty
        ? ['down', 'rest', 'down', 'down']
        : [...song.rhythmPattern];
    final overrides = <String, dynamic>{
      for (final entry in song.sectionRhythms.entries)
        entry.key: Map<String, dynamic>.from(entry.value as Map),
    };
    var selectedSection = '';
    var type = globalType;
    var pattern = [...globalPattern];
    var customSection = false;
    var numerator = song.meterNumerator;
    var denominator = song.meterDenominator;
    const strumOptions = ['down', 'up', 'mute', 'rest'];
    const pickOptions = ['6', '5', '4', '3', '2', '1'];

    String symbol(String value) => switch (value) {
      'down' => '↓',
      'up' => '↑',
      'mute' => '×',
      'rest' => '—',
      _ => value,
    };

    void storeCurrent() {
      if (selectedSection.isEmpty) {
        globalType = type;
        globalPattern = [...pattern];
      } else if (customSection) {
        overrides[selectedSection] = {
          'type': type,
          'pattern': [...pattern],
        };
      } else {
        overrides.remove(selectedSection);
      }
    }

    void loadSection(String name) {
      selectedSection = name;
      if (name.isEmpty) {
        customSection = false;
        type = globalType;
        pattern = [...globalPattern];
        return;
      }
      final raw = overrides[name];
      if (raw is Map) {
        customSection = true;
        type = raw['type'] as String? ?? globalType;
        pattern = List<String>.from(raw['pattern'] ?? globalPattern);
      } else {
        customSection = false;
        type = globalType;
        pattern = [...globalPattern];
      }
    }

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Ритм пісні', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedSection,
                  decoration: const InputDecoration(
                    labelText: 'Для якої частини',
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Уся пісня')),
                    for (final name in song.sectionNames)
                      DropdownMenuItem(value: name, child: Text(name)),
                  ],
                  onChanged: (value) {
                    storeCurrent();
                    update(() => loadSection(value ?? ''));
                  },
                ),
                if (selectedSection.isNotEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Окремий ритм для цієї частини'),
                    subtitle: const Text(
                      'Якщо вимкнено — використовується основний ритм',
                    ),
                    value: customSection,
                    onChanged: (value) => update(() {
                      customSection = value;
                      type = globalType;
                      pattern = [...globalPattern];
                    }),
                  ),
                const SizedBox(height: 8),
                IgnorePointer(
                  ignoring: selectedSection.isNotEmpty && !customSection,
                  child: Opacity(
                    opacity: selectedSection.isNotEmpty && !customSection
                        ? .55
                        : 1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'strum',
                              label: Text('Бій'),
                              icon: Icon(Icons.keyboard_double_arrow_down),
                            ),
                            ButtonSegment(
                              value: 'picking',
                              label: Text('Перебір'),
                              icon: Icon(Icons.multiline_chart),
                            ),
                          ],
                          selected: {type},
                          showSelectedIcon: false,
                          onSelectionChanged: (values) => update(() {
                            final nextType = values.first;
                            if (nextType != type) {
                              type = nextType;
                              pattern = type == 'strum'
                                  ? ['down', 'rest', 'down', 'down']
                                  : ['5', '3', '2', '1', '2', '3'];
                            }
                          }),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Розмір',
                          style: Theme.of(ctx).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final meter in [
                              (numerator: 4, denominator: 4, label: '4/4'),
                              (numerator: 3, denominator: 4, label: '3/4'),
                              (numerator: 6, denominator: 8, label: '6/8'),
                            ])
                              ChoiceChip(
                                label: Text(meter.label),
                                selected: numerator == meter.numerator &&
                                    denominator == meter.denominator,
                                onSelected: (_) => update(() {
                                  numerator = meter.numerator;
                                  denominator = meter.denominator;
                                }),
                              ),
                          ],
                        ),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          initiallyExpanded:
                              !((numerator == 4 && denominator == 4) ||
                                  (numerator == 3 && denominator == 4) ||
                                  (numerator == 6 && denominator == 8)),
                          title: Text('Інші розміри · $numerator/$denominator'),
                          childrenPadding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                          subtitle: const Text(
                            '5/4, 7/8 та інші нестандартні варіанти',
                          ),
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButton<int>(
                                    isExpanded: true,
                                    value: numerator,
                                    items: [
                                      for (int n = 2; n <= 12; n++)
                                        DropdownMenuItem(
                                          value: n,
                                          child: Text('$n'),
                                        ),
                                    ],
                                    onChanged: (value) => update(
                                      () => numerator = value ?? 4,
                                    ),
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 8),
                                  child: Text('/'),
                                ),
                                Expanded(
                                  child: DropdownButton<int>(
                                    isExpanded: true,
                                    value: denominator,
                                    items: const [2, 4, 8, 16]
                                        .map(
                                          (n) => DropdownMenuItem(
                                            value: n,
                                            child: Text('$n'),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (value) => update(
                                      () => denominator = value ?? 4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          type == 'strum'
                              ? 'Послідовність ударів'
                              : 'Послідовність струн',
                        ),
                        if (pattern.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Додай кроки, щоб створити малюнок.'),
                          ),
                        for (final entry in pattern.asMap().entries)
                          Row(
                            children: [
                              Text(
                                '${entry.key + 1}.',
                                style: TextStyle(color: context.soft),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Пересунути ліворуч',
                                onPressed: entry.key == 0
                                    ? null
                                    : () => update(() {
                                        final value = pattern.removeAt(
                                          entry.key,
                                        );
                                        pattern.insert(entry.key - 1, value);
                                      }),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              Expanded(
                                child: PopupMenuButton<String>(
                                  onSelected: (value) =>
                                      update(() => pattern[entry.key] = value),
                                  itemBuilder: (_) => [
                                    for (final value
                                        in (type == 'strum'
                                            ? strumOptions
                                            : pickOptions))
                                      PopupMenuItem(
                                        value: value,
                                        child: Text(
                                          type == 'strum'
                                              ? symbol(value)
                                              : 'Струна $value',
                                        ),
                                      ),
                                  ],
                                  child: Chip(
                                    avatar: Icon(
                                      type == 'strum'
                                          ? Icons.arrow_downward
                                          : Icons.music_note,
                                    ),
                                    label: Text(
                                      type == 'strum'
                                          ? symbol(entry.value)
                                          : 'Струна ${entry.value}',
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Пересунути праворуч',
                                onPressed: entry.key >= pattern.length - 1
                                    ? null
                                    : () => update(() {
                                        final value = pattern.removeAt(
                                          entry.key,
                                        );
                                        pattern.insert(entry.key + 1, value);
                                      }),
                                icon: const Icon(Icons.chevron_right),
                              ),
                              IconButton(
                                tooltip: 'Видалити крок',
                                onPressed: () =>
                                    update(() => pattern.removeAt(entry.key)),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        OutlinedButton.icon(
                          onPressed: pattern.length >= 32
                              ? null
                              : () => update(
                                  () => pattern.add(
                                    type == 'strum' ? 'down' : '5',
                                  ),
                                ),
                          icon: const Icon(Icons.add),
                          label: const Text('Додати крок'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Скасувати'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Зберегти ритм'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || saved != true) return;
    storeCurrent();
    updateState(() {
      song.rhythmType = globalType;
      song.rhythmPattern = globalPattern;
      song.sectionRhythms = overrides;
      song.meterNumerator = numerator;
      song.meterDenominator = denominator;
    });
    await save();
    if (metronomeOn) startMetronome();
  }
}
