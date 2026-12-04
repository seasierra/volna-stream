import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../model.dart';
import '../theme.dart';
import 'details.dart';
import 'downloads.dart';
import 'header.dart';
import 'results.dart';
import 'sidebar.dart';
import 'video.dart';

class Shell extends StatelessWidget {
  const Shell(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final playing = model.player.now;
        final video = model.player.video;
        final inPanel = !model.showDownloads && model.selectedIsPlaying;
        return Scaffold(
          body: Column(children: [
            Header(model),
            Expanded(
              child: Stack(children: [
                Positioned.fill(
                  child: model.showDownloads
                      ? Downloads(model)
                      : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Sidebar(model),
                          Expanded(child: Results(model)),
                          SizedBox(
                            width: (MediaQuery.sizeOf(context).width * 0.365).clamp(360.0, 560.0),
                            child: model.selected == null ? const NoDetails() : Details(model, key: ValueKey(model.selected!.key)),
                          ),
                        ]),
                ),
                if (playing != null && video != null && !inPanel)
                  Positioned(right: 16, bottom: 16, width: 320, child: _Mini(model, playing.title, video)),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

/// Keeps the video in view, as a thumbnail, while browsing elsewhere.
class _Mini extends StatefulWidget {
  const _Mini(this.model, this.title, this.video);
  final AppModel model;
  final String title;
  final VideoController video;

  @override
  State<_Mini> createState() => _MiniState();
}

class _MiniState extends State<_Mini> {
  final _video = GlobalKey<VideoState>();

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    return Material(
      color: side,
      elevation: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: outline)),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AspectRatio(aspectRatio: 16 / 9, child: VideoView(model, widget.video, controls: false, videoKey: _video)),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(children: [
            Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            IconButton(
              tooltip: model.player.playing ? 'Pause' : 'Play',
              onPressed: () => model.player.setPaused(model.player.playing),
              icon: Icon(model.player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            IconButton(tooltip: 'Fullscreen', onPressed: () => _video.currentState?.enterFullscreen(), icon: const Icon(Icons.fullscreen_rounded)),
            IconButton(tooltip: 'Close video', onPressed: model.player.stop, icon: const Icon(Icons.close_rounded)),
          ]),
        ),
      ]),
    );
  }
}
