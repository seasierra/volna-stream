import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';
import 'key_dialog.dart';

class Header extends StatefulWidget {
  const Header(this.model, {super.key});
  final AppModel model;

  @override
  State<Header> createState() => _HeaderState();
}

class _HeaderState extends State<Header> {
  final _query = TextEditingController();
  late String _shown = widget.model.query;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    // A search started elsewhere, such as from the recent list, shows up in the box.
    if (model.query != _shown) _query.text = _shown = model.query;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
      child: Row(children: [
        SizedBox(
          width: 220,
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.play_arrow_rounded, color: background, size: 22),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text('VolnaStream', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(hintText: 'Search movies and series'),
                    onSubmitted: model.runSearch,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => model.runSearch(_query.text), child: const Text('Search')),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 16),
        IconButton.outlined(
          tooltip: 'Watch later',
          isSelected: model.showLater,
          onPressed: model.toggleWatchLater,
          icon: Icon(model.showLater ? Icons.star_rounded : Icons.star_outline_rounded),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          tooltip: 'Downloads',
          isSelected: model.showDownloads,
          onPressed: model.toggleDownloads,
          icon: const Icon(Icons.download_rounded),
        ),
        const SizedBox(width: 12),
        if (model.hasKey == false)
          OutlinedButton(onPressed: () => showKeyDialog(context, model), child: const Text('Add TMDB key'))
        else
          IconButton.outlined(tooltip: 'TMDB key', onPressed: () => showKeyDialog(context, model), icon: const Icon(Icons.key_rounded)),
      ]),
    );
  }
}
