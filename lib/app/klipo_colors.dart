import 'package:material_ui/material_ui.dart';

/// The app's own colors, the ones the [ColorScheme] has no role for. Reached
/// with [KlipoColors.of]; registered in `klipoTheme` and `klipoDarkTheme`.
@immutable
class KlipoColors extends ThemeExtension<KlipoColors> {
  const KlipoColors({
    required this.card,
    required this.editPanel,
    required this.thumbnailPlaceholder,
    required this.badgeScrim,
    required this.dimScrim,
    required this.dragShadow,
    required this.mediaScrim,
    required this.mediaChip,
    required this.onMedia,
    required this.onMediaMuted,
  });

  static const light = KlipoColors(
    card: null,
    editPanel: Color(0xFFD7D9DC),
    thumbnailPlaceholder: Color(0xFFC9CBCF),
    badgeScrim: Color(0xB3000000),
    dimScrim: Color(0xA6000000),
    dragShadow: Color(0x66000000),
    mediaScrim: Colors.black87,
    mediaChip: Colors.black54,
    onMedia: Colors.white,
    onMediaMuted: Colors.white70,
  );

  static const dark = KlipoColors(
    // Lighter than the background, so the black canvas shapes on cards stay
    // visible.
    card: Color(0xFF333333),
    editPanel: Color(0xFF272727),
    thumbnailPlaceholder: Color(0xFF333333),
    badgeScrim: Color(0xB3000000),
    dimScrim: Color(0xA6000000),
    dragShadow: Color(0x66000000),
    mediaScrim: Colors.black87,
    mediaChip: Colors.black54,
    onMedia: Colors.white,
    onMediaMuted: Colors.white70,
  );

  /// Card color; null keeps the theme's default.
  final Color? card;

  /// Behind the editor's editing section (timeline, side panel): a step
  /// stronger than the background behind the preview and the toolbar, so
  /// the three sections read apart.
  final Color editPanel;

  /// Behind a thumbnail that has not loaded.
  final Color thumbnailPlaceholder;

  /// Behind the small badges drawn over a clip.
  final Color badgeScrim;

  /// Over the part of the timeline that is past the video's end.
  final Color dimScrim;

  /// Shadow of a piece lifted by a drag.
  final Color dragShadow;

  /// Bottom gradient that keeps text readable over a gallery thumbnail.
  final Color mediaScrim;

  /// Small label over a gallery thumbnail.
  final Color mediaChip;

  /// Text and icons over media.
  final Color onMedia;

  /// Secondary text over media.
  final Color onMediaMuted;

  /// The extension of the current theme; the built-in one for a theme
  /// that does not register it (tests, other `MaterialApp`s).
  static KlipoColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<KlipoColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  KlipoColors copyWith({
    Color? card,
    Color? editPanel,
    Color? thumbnailPlaceholder,
    Color? badgeScrim,
    Color? dimScrim,
    Color? dragShadow,
    Color? mediaScrim,
    Color? mediaChip,
    Color? onMedia,
    Color? onMediaMuted,
  }) => KlipoColors(
    card: card ?? this.card,
    editPanel: editPanel ?? this.editPanel,
    thumbnailPlaceholder: thumbnailPlaceholder ?? this.thumbnailPlaceholder,
    badgeScrim: badgeScrim ?? this.badgeScrim,
    dimScrim: dimScrim ?? this.dimScrim,
    dragShadow: dragShadow ?? this.dragShadow,
    mediaScrim: mediaScrim ?? this.mediaScrim,
    mediaChip: mediaChip ?? this.mediaChip,
    onMedia: onMedia ?? this.onMedia,
    onMediaMuted: onMediaMuted ?? this.onMediaMuted,
  );

  @override
  KlipoColors lerp(KlipoColors? other, double t) {
    if (other == null) return this;
    return KlipoColors(
      card: Color.lerp(card, other.card, t),
      editPanel: Color.lerp(editPanel, other.editPanel, t)!,
      thumbnailPlaceholder: Color.lerp(
        thumbnailPlaceholder,
        other.thumbnailPlaceholder,
        t,
      )!,
      badgeScrim: Color.lerp(badgeScrim, other.badgeScrim, t)!,
      dimScrim: Color.lerp(dimScrim, other.dimScrim, t)!,
      dragShadow: Color.lerp(dragShadow, other.dragShadow, t)!,
      mediaScrim: Color.lerp(mediaScrim, other.mediaScrim, t)!,
      mediaChip: Color.lerp(mediaChip, other.mediaChip, t)!,
      onMedia: Color.lerp(onMedia, other.onMedia, t)!,
      onMediaMuted: Color.lerp(onMediaMuted, other.onMediaMuted, t)!,
    );
  }
}
