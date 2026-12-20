# Procedural Song Generation Architecture

## Goal

Move Luna Studio's backing-track creation from a small set of fixed templates to controlled procedural composition. Genre and structure presets describe musical constraints and weighted choices; they must not be pre-rendered song recipes.

## Existing foundation

The current model already separates a backing project into sections, segments, harmony events, and an editable arrangement. Keep these as the persisted musical source of truth:

`BackingProject → SongSection → MusicalSegment → HarmonyEvent`

The arrangement remains integer-tick based. Existing audio backend, transport, MIDI export, and ordinary song/lyric models are out of scope.

## Generation pipeline

1. **Request** — immutable inputs: key/scale, genre, tempo, meter, form preferences, variation amount, seed, and generator version.
2. **Random source** — stable deterministic PRNG. Same request + seed + generator version must produce identical output.
3. **Structure planner** — weighted selection of section roles, repetitions, lengths, transitions, and energy arc, with hard musical/form constraints.
4. **Harmony planner** — choose functional progressions in the selected key; consider cadence, harmonic rhythm, repetition, and voice-leading.
5. **Part generators** — independently generate percussion, bass, harmony voicings, and melody. Each part uses derived seeds so regenerating one part does not perturb the others.
6. **Composer** — place local events on the shared integer-tick timeline and combine sections into an arrangement.
7. **Validator** — enforce key membership where required, register, event bounds, valid track references, section duration, and musical constraints.
8. **Persistence** — store actual generated events and metadata, not only a seed.

## Determinism and variation

Use a stable PRNG implementation rather than `seed % N` or global random state. Derive sub-seeds from stable identifiers (project, section, segment, track, operation). A track reroll must not change other tracks. Variation controls the width of weighted candidate selection, not the validity constraints.

## Genre profiles

Genre profiles define weighted rhythmic, harmonic, melodic, and instrumentation preferences. They should influence all relevant generation stages rather than selecting one fixed groove. Initial profiles should build on existing acoustic, rock, ballad, and blues behavior.

## Editing and regeneration

Support regeneration at project, section, segment, and individual-track scope. Respect lock/freeze state. When source harmony changes, mark dependent generated material stale without silently deleting or overwriting manual edits. Preserve current lock/stale semantics.

## Persistence compatibility

Persist the complete arrangement and section data alongside seed, generation parameters, generator version, and provenance/fingerprints. Existing snapshots must remain readable. Introduce a schema migration only if a required field cannot be safely defaulted; do not invalidate current v1 snapshots.

## Authentication scope

Restore the previous Web Google popup flow now that COOP/COEP isolation headers are absent. Use the original Google popup flow on Web instead of redirect sign-in. Keep Firebase config validation, stage-aware startup errors, independent initialization timeouts, and normal auth-state restoration; no redirect-result processing is required. Native Google provider sign-in remains unchanged.

## Non-goals

- No AI service or external generation API.
- No changes to SpessaSynth, audio backend, transport, or MIDI clock.
- No random unconstrained notes.
- No loss of old saved arrangements or manual edits.

## Verification

- Stable output for identical request/seed/version.
- Different seeds produce meaningfully different but valid compositions.
- Genre and variation influence structure, harmony, and each instrument part.
- Rerolling one part leaves all other parts byte-for-byte unchanged.
- Locked/manual events survive regeneration.
- Legacy snapshots load without data loss.
- Firebase popup sign-in and email/password paths are verified.
- CI formatter, analyzer, tests, Web build, and audio smoke test pass.
