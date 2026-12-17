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
- The Web build is supported. It needs the `init_soloud.js` script in `web/index.html`; cross-origin isolation enables AudioWorklet rendering, but is optional and must not be enabled blindly because COOP/COEP can affect auth popups and third-party resources.
- SoundFont Kit can load SF2/SF3/SFZ and supports per-note voices, note-on/note-off, sample preloading, scheduled playback and an isolate synthesis mode. This is a better path to actual instrument timbres than expanding the current sine-wave renderer.

**Implementation plan:**
1. Add an isolated SoLoud initialization/service layer and verify Android + Web startup before replacing any playback.
2. Prototype a single shared engine clock with a preloaded instrument source, note-on scheduling, scheduled note-off, pause/seek/loop cancellation, and a bounded voice pool.
3. Compare CPU/memory for preloaded samples versus isolate synthesis; avoid preloading an entire large SoundFont by default.
4. Only after both platform tests pass, route generated arrangement events to voices and retain WAV rendering for export/fallback.

**Status update (2026-12-17):** `flutter_soloud: ^4.1.7` is now added and `ArrangementAudioBackend` schedules per-note voices against the SoLoud engine clock. The generator UI uses this realtime path; `ArrangementPcmRenderer` remains for offline preview/export tests. Current voices are procedural waveforms plus generated drum one-shots, not SoundFont presets. SoundFont Kit is not yet integrated.
