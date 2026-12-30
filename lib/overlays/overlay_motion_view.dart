import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../editor/domain/overlay_motion.dart';
import 'overlay_motion_scene.dart';

/// Draws a still piece (built once by [piece], filling [size]) with the
/// [motion] of an overlay lasting [durationUs], [elapsedUs] after its start.
/// The scene is the one the export draws. The piece may leave its box (a
/// slide, a zoom): nothing is clipped here.
class OverlayMotionView extends StatefulWidget {
  const OverlayMotionView({
    required this.motion,
    required this.durationUs,
    required this.elapsedUs,
    required this.size,
    required this.piece,
    this.letters = const [],
    super.key,
  });

  final OverlayMotion motion;
  final int durationUs;
  final int elapsedUs;
  final Size size;

  /// The reveal rectangles of the piece, for the letters effect.
  final List<Rect> letters;

  final WidgetBuilder piece;

  @override
  State<OverlayMotionView> createState() => _OverlayMotionViewState();
}

class _OverlayMotionViewState extends State<OverlayMotionView> {
  late OverlayMotionScene _scene = _build();

  OverlayMotionScene _build() => overlayMotionScene(
    motion: widget.motion,
    durationUs: widget.durationUs,
    letters: widget.letters,
  );

  @override
  void didUpdateWidget(OverlayMotionView old) {
    super.didUpdateWidget(old);
    if (old.motion != widget.motion ||
        old.durationUs != widget.durationUs ||
        !listEquals(old.letters, widget.letters)) {
      _scene = _build();
    }
  }

  @override
  Widget build(BuildContext context) {
    final frame = _scene.scene.frameAt(widget.elapsedUs);
    if (frame == null) return const SizedBox.shrink();
    final box = _scene.boxOf(widget.size);
    final piece = widget.piece(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final sprite in frame.sprites)
          Positioned.fill(
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..translateByDouble(
                  (sprite.pose.cx - 0.5) * box.width,
                  (sprite.pose.cy - 0.5) * box.height,
                  0,
                  1,
                )
                ..scaleByDouble(sprite.pose.sx, sprite.pose.sy, 1, 1),
              child: Opacity(
                opacity: sprite.pose.alpha.clamp(0.0, 1.0),
                child: sprite.clip.isEmpty
                    ? piece
                    : ClipPath(
                        clipBehavior: Clip.hardEdge,
                        clipper: _RectsClipper(sprite.clip),
                        child: piece,
                      ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Clips to rectangles given as fractions of the clipped box.
class _RectsClipper extends CustomClipper<Path> {
  const _RectsClipper(this.rects);

  final List<Rect> rects;

  @override
  Path getClip(Size size) {
    final path = Path();
    for (final r in rects) {
      path.addRect(
        Rect.fromLTRB(
          r.left * size.width,
          r.top * size.height,
          r.right * size.width,
          r.bottom * size.height,
        ),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(_RectsClipper old) => !listEquals(old.rects, rects);
}
