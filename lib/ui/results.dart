import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';
import 'title_parts.dart';

const _sorts = {'popular': 'Popular', 'newest': 'Newest', 'rated': 'Top rated', 'title': 'Title'};

class Results extends StatelessWidget {
  const Results(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final saved = model.showLater;
    final titles = saved ? model.later : model.results;
    final shown = titles.length;
    final more = !saved && model.nextPage != null;
    final status = saved ? (shown == 0 ? 'Nothing saved yet. Star a title to keep it here.' : '') : model.status;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // The sort choice drops below the heading when the column is narrow.
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, children: [
            Text(saved ? 'Watch later' : model.heading, style: const TextStyle(fontSize: 28, height: 36 / 28, fontWeight: FontWeight.w700)),
            if (shown > 0) Text(count(shown, 'title'), style: const TextStyle(color: muted, fontSize: 18)),
          ]),
          // Starred titles stay in the order they were starred.
          if (!saved) SizedBox(
            width: 240,
            child: Row(children: [
              const Text('Sort  ', style: TextStyle(color: muted, fontSize: 18)),
              Expanded(
                child: DropdownButton<String>(
                  value: model.sort,
                  isExpanded: true,
                  dropdownColor: panel,
                  style: const TextStyle(fontFamily: 'Segoe UI', color: ink, fontSize: 19, fontWeight: FontWeight.w600),
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final e in _sorts.entries)
                      // A text search comes ranked by how well it matches.
                      DropdownMenuItem(value: e.key, child: Text(e.key == 'popular' && model.query.isNotEmpty ? 'Best match' : e.value, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (value) => model.chooseSort(value!),
                ),
              ),
            ]),
          ),
        ]),
        if (status.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 14), child: SelectableText(status, style: const TextStyle(color: muted))),
        const SizedBox(height: 24),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 20),
            itemCount: shown + (more ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == shown) {
                return Center(
                  child: OutlinedButton(
                    onPressed: model.loading ? null : () => model.search(append: true),
                    child: const Text('Load more'),
                  ),
                );
              }
              final item = titles[i];
              return TitleCard(model, item, key: ValueKey(item.key));
            },
          ),
        ),
      ]),
    );
  }
}

class TitleCard extends StatelessWidget {
  const TitleCard(this.model, this.item, {super.key});
  final AppModel model;
  final Item item;

  /// Kind and year at the left, then votes and rating, then the star.
  Widget _head() {
    // Each line travels with the fact after it, so wrapping leaves none behind.
    final facts = [
      for (final (i, text) in item.headline.indexed)
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (i > 0) ...[const Divide(), const SizedBox(width: 14)],
          Flexible(child: Text(text, style: headlineStyle)),
        ]),
    ];
    final numbers = Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (item.votes > 0) ...[
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.people_alt_outlined, size: 14, color: muted),
          const SizedBox(width: 5),
          Text('${item.votes}', style: headlineStyle),
        ]),
        const Divide(),
      ],
      Tooltip(
        message: count(item.votes, 'vote'),
        child: Text(item.score, style: headlineStyle.copyWith(color: link)),
      ),
    ]);
    final star = LaterButton(model, item);
    return LayoutBuilder(builder: (context, constraints) {
      // A narrow card lets them wrap instead.
      if (constraints.maxWidth < 380) {
        return Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [...facts, numbers, star]);
      }
      return Row(children: [
        Expanded(child: Wrap(spacing: 14, children: facts)),
        const SizedBox(width: 12),
        numbers,
        const SizedBox(width: 12),
        star,
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = model.selected?.key == item.key;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? accent : line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => model.select(item),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(builder: (context, constraints) {
              final small = constraints.maxWidth < 380;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Thumbnail(item.poster, width: small ? 70 : 96, height: small ? 95 : 130),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _head(),
                      const SizedBox(height: 8),
                      Text(item.title, style: const TextStyle(fontSize: 18, height: 25 / 18, fontWeight: FontWeight.w600)),
                      if (item.genres.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(spacing: 6, runSpacing: 6, children: [for (final genre in item.genres) TagChip(genre)]),
                      ],
                    ]),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: Text(item.original ?? '', style: const TextStyle(color: faint, fontSize: 12, height: 21 / 12))),
                  const SizedBox(width: 16),
                  Text(formatDate(item.date), style: const TextStyle(color: faint, fontSize: 12, height: 21 / 12)),
                ]),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class Thumbnail extends StatelessWidget {
  const Thumbnail(this.poster, {required this.width, required this.height, super.key});
  final String? poster;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final url = poster;
    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: Container(
        width: width,
        height: height,
        color: chosen,
        child: url == null ? const SizedBox.shrink() : Image.network(url, fit: BoxFit.cover, cacheHeight: 260, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      ),
    );
  }
}
