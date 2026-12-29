# Klipo

Simple, offline Android video editor. No watermark, no accounts. The only network use is the optional synced lyrics search (lrclib.net), which sends just the search text.

Phase 1: import, preview, trim, split, delete and export to the gallery.

## Stack

- Flutter (stable), Android only, `minSdk 29`.
- Kotlin engine in `android/` built on Jetpack Media3 (Transformer, Effect, ExoPlayer).
- Pigeon for Dart ↔ Kotlin communication. Riverpod for state.

## Structure

```text
lib/
  main.dart
  app/                     App widget, dark theme, routes
  core/time/               Microsecond helpers and time formatting
  home/presentation/       Home screen ("Nuevo video")
  editor/
    domain/                Pure Dart: Project, Clip, editing operations, undo/redo history
    application/           Riverpod controllers (editor state, playback)
    presentation/
      widgets/             Preview, transport bar, edit toolbar
      timeline/            Thumbnail strip, centered playhead, trim handles, pinch zoom
  export/
    application/           Export controller (progress, cancel, errors)
    presentation/          Export progress UI
  engine/                  Dart client of the native engine
    generated/             Pigeon output (do not edit)
pigeons/                   Pigeon API definitions (source of truth for the bridge)
test/
  editor/domain/           Unit tests for editing logic and history
  helpers/                 Shared fakers and mocks

android/app/src/main/kotlin/com/klipo/klipo_mobile/
  MainActivity.kt
  bridge/                  Pigeon host API implementations (generated code lives here too)
  picker/                  Android video picker, content:// URIs (never copied)
  engine/                  VideoEngine interface and engine models
    media3/                The only place Media3 is used: preview, thumbnails, export
  export/                  Foreground service, MediaStore writer, storage checks
```

## Feature modules

Optional pieces of the app live in `lib/features/<name>/` and plug into the
core through `KlipoFeature` contributions (`lib/core/features/`): editor tools
(toolbar buttons and side-panel shortcuts), audio-panel sources, transport actions, editor app-bar
actions, home actions, export steps, and (types only for now) timeline rows,
preview layers and overlay renderers. The core never imports `lib/features/`.

- **Add one**: create `lib/features/<name>/<name>.dart` exporting a
  `KlipoFeature` with a unique `id`, and add it to the list in `lib/main.dart`.
- **Remove one**: delete its folder and its entry in `lib/main.dart`; the app
  keeps compiling. The header comment of each module says what it contributes.
- **Turn some off at build time**:
  `flutter run --dart-define=KLIPO_DISABLED_FEATURES=speed,effects`
  (ids: audio, text_overlay, image_overlay, speed, effects, volume, canvas,
  voiceover, replace, duplicate, freeze, fullscreen, layout_toggle, theme_toggle,
  export_resolutions, filters, adjust, transitions, gallery). Project data of a disabled feature is kept; only its
  editing UI disappears.

### Color filters (LUTs)

The "Filtros" feature bundles `assets/filters/` (about 3 MB): a manifest, one
N x N^2 LUT PNG and one thumbnail per filter, and the sample picture. They are
generated from `.cube` files and committed; to rebuild them (from `mobile/`):

```sh
dart run tool/build_filters.dart [<luts-dir>] [<sample.jpeg>]
```

Defaults are `../ON1_All_LUTs` (its "For Other Programs" folders) and
`../img_filtro.jpeg`. The engine loads the LUT PNG of a clip's filter and
applies it with Media3's `SingleColorLut`, in the preview and the export.

## Development

```sh
flutter pub get
flutter run
flutter analyze
flutter test
```

## Branches and releases

- `main` (releases) ← `develop` (integration) ← `feat/*`, `fix/*`, `chore/*`.
- Every merge into `main` publishes a release candidate `vX.Y.Z-N`; promote it with the
  `Promote release candidate` workflow after testing.
- Commits and PR titles follow Conventional Commits.
