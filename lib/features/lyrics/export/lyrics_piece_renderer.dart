import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/hash/stable_hash.dart';
import '../../../export/application/overlay_png_cache.dart';
import '../../../export/application/overlay_renderer.dart' show writeOverlayPng;
import '../application/lyrics_layout.dart';
import '../application/lyrics_piece.dart';

/// Draws piece [piece] of the lyrics [layout] (see [LyricsPiece]) at
/// [fontSize] onto a transparent bitmap of its own size and writes it as a
/// PNG; returns its path. The caller picks [fontSize] so the pieces of one
/// overlay share the scale of its box.
typedef LyricsPieceRenderer = Future<String> Function(
  LyricsLayout layout,
  int piece,
  double fontSize,
  OverlayPngCache png,
);

/// The Flutter lyrics renderer; tests override it.
final lyricsRendererProvider = Provider<LyricsPieceRenderer>(
  (ref) =>
      (layout, piece, fontSize, png) =>
          renderLyricsPiecePng(layout, piece, fontSize, png),
);

/// The real [LyricsPieceRenderer], writing to [directory] (by default the
/// same cache folder as texts).
Future<String> renderLyricsPiecePng(
  LyricsLayout layout,
  int piece,
  double fontSize,
  OverlayPngCache png, {
  Directory? directory,
}) async {
  final scale = fontSize / LyricsLayout.referenceFontSize;
  final size = layout.pieceSize(piece) * scale;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(scale);
  layout.paintPiece(canvas, piece);
  // The piece goes in the name as is: hashing it with the rest can collide.
  final content = layout.content;
  final key = stableHash(
    '${content.timedLrc}|${content.style.name}|${content.font.name}|'
    '${content.weight.name}|${content.sizeFraction}|${content.color}|'
    '${content.background}|${content.songOffsetUs}|${content.audioId}|'
    '$fontSize',
  );
  final name = switch (piece) {
    LyricsPiece.waiting => 'waiting',
    LyricsPiece.cursor => 'cursor',
    _ => '$piece',
  };
  return writeOverlayPng(
    recorder.endRecording(),
    size.width.ceil(),
    size.height.ceil(),
    'lyrics_${key}_$name',
    directory,
    png,
  );
}
