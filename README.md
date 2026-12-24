# Klipo

Simple, offline Android video editor. No watermark, no accounts, no internet.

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
