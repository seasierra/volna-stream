import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../model.dart';

/// The video as a thumbnail, which can go fullscreen. Controls and the buffering note belong
/// to the video, so they follow it there.
class VideoView extends StatelessWidget {
  const VideoView(this.model, this.controller, {this.controls = true, this.videoKey, super.key});
  final AppModel model;
  final VideoController controller;

  /// Whether the thumbnail shows controls; fullscreen always does.
  final bool controls;

  /// Lets the surroundings send the video fullscreen.
  final GlobalKey<VideoState>? videoKey;

  @override
  Widget build(BuildContext context) => Video(
        key: videoKey,
        controller: controller,
        controls: (state) => Stack(children: [
          Positioned.fill(
            child: Builder(
              builder: (context) => controls || isFullscreen(context) ? AdaptiveVideoControls(state) : const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Builder(builder: (context) => BufferingNote(model, translucent: isFullscreen(context))),
            ),
          ),
        ]),
      );
}

class BufferingNote extends StatelessWidget {
  const BufferingNote(this.model, {this.translucent = false, super.key});
  final AppModel model;

  /// Lets the picture show through, as in fullscreen.
  final bool translucent;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final text = model.bufferingLine;
          if (text.isEmpty) return const SizedBox.shrink();
          return Align(
            // Below the spinner in the middle.
            alignment: const Alignment(0, 0.55),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: translucent ? Colors.black38 : Colors.black87,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: translucent ? Colors.white70 : Colors.white,
                  fontSize: 13,
                  decoration: TextDecoration.none,
                  // Keeps the words readable over a bright picture.
                  shadows: translucent ? const [Shadow(blurRadius: 4)] : null,
                ),
              ),
            ),
          );
        },
      );
}
