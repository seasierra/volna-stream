import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';

/// The magnets there are for the selected title, with a series' season and episode to pick.
class MagnetList extends StatefulWidget {
  const MagnetList(this.model, {super.key});
  final AppModel model;

  @override
  State<MagnetList> createState() => _MagnetListState();
}

class _MagnetListState extends State<MagnetList> {
  /// More than this many are shown only when asked for.
  static const _short = 6;
  bool _all = false;

  Widget _pick(String label, int value, Map<int, String> choices, ValueChanged<int> chosen) => Semantics(
        label: label,
        container: true,
        child: DropdownButton<int>(
          value: value,
          isDense: true,
          dropdownColor: panel,
          items: [for (final MapEntry(:key, value: name) in choices.entries) DropdownMenuItem(value: key, child: Text(name))],
          onChanged: (picked) {
            if (picked != null && picked != value) chosen(picked);
          },
        ),
      );

  Widget _offer(Offer offer) {
    final model = widget.model;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        selected: model.isChosen(offer),
        child: Tooltip(
          message: offer.title,
          waitDuration: const Duration(milliseconds: 600),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.all(12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: model.isChosen(offer) ? accent : outline),
            ),
            onPressed: model.busy ? null : () => model.choose(offer),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(offer.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: soft)),
              if (offer.filename != null) Text(offer.filename!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted)),
              const SizedBox(height: 4),
              Text(offer.details, style: const TextStyle(color: muted)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final offers = model.offers ?? const <Offer>[];
    final seasons = model.seasons;
    final season = seasons.where((s) => s.number == model.season).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 14, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        const Text('Magnets', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        if (season != null) ...[
          _pick('Season', season.number, {for (final s in seasons) s.number: s.name}, model.chooseSeason),
          _pick('Episode', model.episode, {for (var e = 1; e <= season.episodes; e++) e: 'Episode $e'}, model.chooseEpisode),
        ],
      ]),
      const SizedBox(height: 10),
      if (model.offersNote.isNotEmpty) SelectableText(model.offersNote, style: const TextStyle(color: muted)),
      if (model.offersFailed) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: model.findOffers, child: const Text('Try again'))),
      for (final offer in _all ? offers : offers.take(_short)) _offer(offer),
      if (offers.length > _short)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(() => _all = !_all), child: Text(_all ? 'Show fewer' : 'Show all ${offers.length}')),
        ),
    ]);
  }
}
