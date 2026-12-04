import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';
import 'downloads.dart';
import 'magnet_list.dart';
import 'title_parts.dart';
import 'video.dart';

/// Holds the details panel's place while no title is selected.
class NoDetails extends StatelessWidget {
  const NoDetails({super.key});

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: side, border: Border(left: BorderSide(color: line))),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: const Text('Select a title to see it here.', textAlign: TextAlign.center, style: TextStyle(color: muted)),
      );
}

class Details extends StatefulWidget {
  const Details(this.model, {super.key});
  final AppModel model;

  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> {
  final _scroll = ScrollController();
  String? _shot;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _picture(String url, {BoxFit fit = BoxFit.contain}) =>
      Image.network(url, fit: fit, errorBuilder: (_, _, _) => const SizedBox.shrink());

  /// The video while this title plays, otherwise a picture, with a Watch button once there is
  /// something to watch.
  Widget _media() {
    final model = widget.model;
    final video = model.player.video;
    final shown = _shot ?? model.info?.backdrop ?? model.selected!.poster;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: model.selectedIsPlaying ? Colors.black : chosen,
          child: model.selectedIsPlaying && video != null
              ? VideoView(model, video)
              : Stack(alignment: Alignment.center, fit: StackFit.expand, children: [
                  if (shown != null) _picture(shown),
                  if (!model.selectedIsPlaying && model.hasSource)
                    Center(
                      child: IconButton.filled(
                        tooltip: 'Watch',
                        iconSize: 44,
                        style: IconButton.styleFrom(fixedSize: const Size.square(80)),
                        onPressed: model.busy ? null : model.play,
                        icon: const Icon(Icons.play_arrow_rounded),
                      ),
                    ),
                ]),
        ),
      ),
    );
  }

  /// Start, Stop and Pause look alike: one height, and a faint outline when they cannot be used.
  static ButtonStyle _controlStyle({bool main = false, bool armed = false}) {
    WidgetStateProperty<T> unlessOff<T>(T on, T off) =>
        WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled) ? off : on);
    return ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 45)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      backgroundColor: unlessOff(main ? accent : panel, Colors.transparent),
      foregroundColor: unlessOff(armed ? danger : (main ? background : ink), offText),
      side: unlessOff(main ? BorderSide.none : BorderSide(color: armed ? danger : outline), const BorderSide(color: offLine)),
      textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Segoe UI', fontSize: 17, fontWeight: FontWeight.w600)),
    );
  }

  /// Shrinks the label rather than breaking it when the panel is narrow.
  Widget _button(String label, IconData icon, VoidCallback? onPressed, {bool main = false, bool armed = false}) => OutlinedButton(
        style: _controlStyle(main: main, armed: armed),
        onPressed: onPressed,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [Icon(icon, size: 22), const SizedBox(width: 10), Text(label)]),
        ),
      );

  /// The magnet link this title has.
  Widget _source(String attached) {
    final model = widget.model;
    return Row(children: [
      const Icon(Icons.link_rounded, size: 18, color: muted),
      const SizedBox(width: 8),
      Expanded(child: Text(magnetName(attached), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: soft))),
      TextButton(onPressed: model.busy ? null : model.detachMagnet, child: const Text('Remove magnet')),
    ]);
  }

  /// The description, who made it, and a series' seasons.
  List<Widget> _about(Info info) {
    const faded = TextStyle(color: muted, height: 1.4);
    return [
      if (info.tagline.isNotEmpty) ...[const SizedBox(height: 15), Text(info.tagline, style: faded.copyWith(fontStyle: FontStyle.italic))],
      if (info.overview.isNotEmpty) ...[const SizedBox(height: 15), SelectableText(info.overview, style: const TextStyle(color: soft, height: 1.45))],
      if (info.makers.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('${info.item.kind == 'tv' ? 'Created by' : 'Directed by'} ${info.makers.join(', ')}', style: faded),
      ],
      if (info.cast.isNotEmpty) ...[const SizedBox(height: 6), Text('With ${info.cast.join(', ')}', style: faded)],
      if (info.seasons.isNotEmpty) const SizedBox(height: 12),
      for (final season in info.seasons)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            Expanded(child: Text(season.name, style: const TextStyle(color: soft))),
            Text([count(season.episodes, 'episode'), if (season.date.length >= 4) season.date.substring(0, 4)].join(' · '), style: faded),
          ]),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final info = model.info;
    final item = info?.item ?? model.selected!;
    final files = model.files;
    final shots = info?.shots ?? const <String>[];
    final here = model.selectedIsPlaying;
    final line_ = model.playbackLine;
    if (!shots.contains(_shot)) _shot = null;
    return Container(
      decoration: const BoxDecoration(color: side, border: Border(left: BorderSide(color: line))),
      child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(23, 15, 14, 20), children: [
        _media(),
        const SizedBox(height: 15),
        Row(children: [
          Expanded(
            child: Wrap(spacing: 1, children: [
              for (final text in item.headline)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), child: Text(text, style: headlineStyle)),
            ]),
          ),
          const SizedBox(width: 12),
          LaterButton(model, item),
        ]),
        const SizedBox(height: 12),
        SelectableText(item.title, style: const TextStyle(fontSize: 23, height: 30 / 23, fontWeight: FontWeight.w700)),
        if (item.original != null) Text(item.original!, style: const TextStyle(color: muted)),
        if (item.genres.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final genre in item.genres) TagChip(genre, large: true)]),
        ],
        const SizedBox(height: 15),
        Text(
          [item.score, if (item.votes > 0) count(item.votes, 'vote'), info?.length ?? '', formatDate(item.date)].where((s) => s.isNotEmpty).join(' · '),
          style: const TextStyle(color: muted, fontSize: 18, height: 24 / 18),
        ),
        const SizedBox(height: 14),
        Semantics(
          label: 'Download',
          container: true,
          child: Row(children: [
            Expanded(child: _button('Start', Icons.download_rounded, model.canStart ? model.startDownload : null, main: true)),
            const SizedBox(width: 10),
            Expanded(
              child: Tooltip(
                message: 'Stop the download and delete its files',
                child: ConfirmButton(
                  'Stop',
                  'Delete?',
                  model.canStop ? model.stopDownload : null,
                  builder: (label, armed, press) => _button(label, Icons.stop_rounded, press, armed: armed),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: _button('Pause', Icons.pause_rounded, model.canPause ? model.pauseDownload : null)),
          ]),
        ),
        const SizedBox(height: 10),
        if (model.magnet != null) _source(model.magnet!),
        if (here)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: model.player.stop, child: const Text('Close video')),
          ),
        if (line_.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 12), child: SelectableText(line_, style: const TextStyle(color: muted))),
        // A single video needs no list.
        if (files != null && files.files.length > 1) ...[
          const SizedBox(height: 12),
          for (final file in files.files)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.all(12),
                  side: BorderSide(color: here && model.player.now!.file == file.index ? accent : outline),
                ),
                onPressed: () => model.playFile(files.torrent, file, item: item),
                child: Text('▶ ${file.name} (${formatSize(file.size)})'),
              ),
            ),
        ],
        if (model.note.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 12), child: SelectableText(model.note, style: const TextStyle(color: muted))),
        const SizedBox(height: 12),
        MagnetList(model, key: ValueKey('${item.key} ${model.season} ${model.episode}')),
        if (info != null) ..._about(info),
        const SizedBox(height: 15),
        GridView.count(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 3,
          childAspectRatio: 16 / 9,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          children: [
            for (final (i, url) in shots.indexed)
              Semantics(
                button: true,
                label: 'Picture ${i + 1}',
                child: Material(
                  color: chosen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: _shot == url ? accent : outline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      setState(() => _shot = _shot == url ? null : url);
                      _scroll.jumpTo(0);
                    },
                    child: Ink.image(image: NetworkImage(url), fit: BoxFit.cover),
                  ),
                ),
              ),
          ],
        ),
      ]),
    );
  }
}
