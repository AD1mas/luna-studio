# Ухвалені рішення

- Музична студія має власний маршрут. Гриф і текст користуються спільною послідовністю акордів.
- Тексти, світи й ідеї залишаються локальними. Експорт однієї пісні створює незалежну копію.
- Для історії змін використовуємо короткі гілки й Pull Request до main. Рішення про злиття приймає автор.
- Вебзбірку та git bundle поширюємо в архіві окремо від вихідного коду Git.

- Головна бібліотека показує композиції; папки та файлові операції належать окремому провіднику.
- Початкове сортування бібліотеки — за локальною датою останнього відкриття.
- У бою × означає навмисний приглушений удар, а — повну паузу; це різні токени даних.
- Семантична версія та numeric version code задаються в pubspec.yaml; номер CI-збірки — окремо з GitHub Actions.

- Кошик — системний розділ провідника; папки та композиції можна перетягнути до нього й відновити. Стан кошика папок локальний для пристрою та не синхронізується як частина дерева.
- На сенсорних пристроях коротке натискання відкриває, довге натискання починає перетягування; на desktop перетягування починається звичайним drag.


## 2026-12-17 — Real-time audio backend for arrangement playback

**Decision:** Do not use `audioplayers` as the event scheduler or polyphonic instrument engine. Keep it for the current offline WAV preview and simple one-shot playback only.

**Preferred backend candidate:** `flutter_soloud` 4.1.7 for the first realtime implementation; SoundFont instrument support remains a follow-up.

**Why:**
- `audioplayers` exposes one active source per player; launching many player instances does not provide a shared sample-accurate arrangement clock.
- SoLoud exposes multiple concurrent voices and sample-accurate `playScheduled` scheduling against the engine clock, including scheduled stops/fades. It also has mixing buses, waveform generation and native low-latency options.
- The Web build is supported. SoLoud 4.1.7 requires `libflutter_soloud_plugin.js` and `init_module.dart.js` in `web/index.html`; this version uses the single-threaded WASM path and does not require COOP/COEP. AudioWorklet is a later upgrade path.
- SoundFont Kit can load SF2/SF3/SFZ and supports per-note voices, note-on/note-off, sample preloading, scheduled playback and an isolate synthesis mode. This is a better path to actual instrument timbres than expanding the current sine-wave renderer.

**Implementation plan:**
1. Implemented: initialize SoLoud through an isolated service and use a single engine clock for Android/Web.
2. Implemented prototype: preloaded per-pitch waveform sources, generated percussion one-shots, note scheduling, scheduled release, pause/resume, loop cancellation and a bounded active voice count.
3. Next: test CPU/memory and audible quality on real Android/Web devices; compare procedural voices with SoundFont Kit.
4. Only after platform testing, consider SoundFont presets, optional export capture and a native AudioWorklet upgrade.

**Status update (2026-12-17):** `flutter_soloud: ^4.1.7` is now added and `ArrangementAudioBackend` schedules per-note voices against the SoLoud engine clock. The generator UI uses this realtime path; `ArrangementPcmRenderer` remains for offline preview/export tests. Current voices are procedural waveforms plus generated drum one-shots, not SoundFont presets. SoundFont Kit is not yet integrated.


## 2026-12-18 — Song-level backing generation

**Decision:** The primary goal of Music Space is a generated backing arrangement that develops across a complete song, not a static four-chord loop.

- Use three primary views: Segment Timeline, Full Sound Track, and Tools.
- Model song sections (intro, verse, pre-chorus, chorus, bridge, transitions, outro, etc.) containing one or more independently sized musical segments.
- Key/tonality is the source of truth for automatic chord generation and melodic constraints. Chords may also be entered/edited manually. Key detection remains an explicit suggestion, never a silent overwrite of a manual key.
- Genre/style and section role jointly shape harmony, groove, bass, voicing, melody, density, register, tension and transitions.
- Support regeneration at project, section, segment and individual-part scope. Locked/frozen parts survive unrelated regeneration.
- Distinguish generation templates from exact backing snapshots; snapshots store actual events as well as seeds and settings.
- Keep generation controls out of the bottom transport dock. Place them with the project/section/segment/part they affect.
- Remove drag sorting; do not replace it with free x/y module positioning. Keep the fretboard in its current context for this phase; later it should consume the shared tonal context.
- Update architecture and project documentation before changing domain code or UI.


### 0.5.3 workspace interaction
- Remove drag-sort and free positioning from the backing workspace; navigation between the three primary views is explicit and stable.
- Keep generation controls with the song/segment editing context, not in the always-visible transport.
- Keep transport limited to playback, stop, progress, loop and save controls; adapt it to narrow screens without horizontal overflow.


## 2026-12-18 — Backing Studio UX та продуктивність

**Decision:** Після поточного song-level етапу стабілізувати робочий простір за окремою погодженою специфікацією `MUSIC_SPACE_UX_PLAN.md`. Документування вимог передує реалізації.

- 120 BPM є початковим значенням лише для нової генерації пісень і нових backing-проєктів. Існуючі пісні та збережені snapshots не переписуються.
- Гриф закритий за замовчуванням, бере гаму зі спільного тонального контексту проєкту, має компактніше компонування та більший мінімальний розмір. Налаштування розташовуються праворуч і розгортаються вертикально, не зсуваючи гриф.
- Перед оптимізацією грифа вимірюються затримки workspace та rebuild/frame behavior; оптимізація спрямована на підтверджені гарячі місця.
- Сегменти показуються inline всередині карток частин композиції. Наявне меню редагування сегментів залишається без змін.
- Повна звукова доріжка показує маркери частин композиції. Її playhead використовує спільний стан transport із нижнім програвачем.
- Картка проєкту має фіксований порядок: тональність, кількість акордів, акорди, BPM, розмір, структура частин.
- Підтвердження гармонії має три окремі стани: не обрано, не підтверджено після змін, підтверджено.
- «Ймовірна тональність» належить до контексту налаштувань «Гармонія», поруч із категорією та тональністю. Вимкнення програмної підказки лише приглушує її відображення й не змінює музичні дані.
- Підсвічування активної частини/сегмента під час відтворення додається лише якщо воно не створює зайвих глобальних rebuild-ів або відчутного навантаження.
- Генераційні параметри не видаляються без перевірки їхнього реального впливу на музичний результат; складніші налаштування можна згрупувати окремо.
- Реалізація ведеться в поточній feature-гілці PR #23; `main` та merge залишаються під контролем автора.
