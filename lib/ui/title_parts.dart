/// Pieces a title shows both in the list and in the details panel.
library;

import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';

const headlineStyle = TextStyle(fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w600, color: muted);

class TagChip extends StatelessWidget {
  const TagChip(this.text, {this.large = false, super.key});
  final String text;

  /// The size used in the details panel.
  final bool large;

  @override
  Widget build(BuildContext context) => Container(
        padding: large ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3) : const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: chosen, border: Border.all(color: outline), borderRadius: BorderRadius.circular(8)),
        child: Text(
          text,
          style: TextStyle(color: soft, fontSize: large ? 14 : 13, height: large ? 20 / 14 : 18 / 13),
        ),
      );
}

/// A thin upright line between two facts about a title.
class Divide extends StatelessWidget {
  const Divide({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(width: 1, height: 16, child: ColoredBox(color: outline));
}

/// Stars a title to watch later, or takes the star away.
class LaterButton extends StatelessWidget {
  const LaterButton(this.model, this.item, {super.key});
  final AppModel model;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final saved = model.isLater(item.key);
    return Semantics(
      toggled: saved,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: saved ? ink : muted,
          backgroundColor: Colors.transparent,
          side: const BorderSide(color: outline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          minimumSize: const Size(0, 30),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          textStyle: const TextStyle(fontFamily: 'Segoe UI', fontSize: 13, fontWeight: FontWeight.w600),
        ),
        onPressed: () => model.toggleLater(item),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(saved ? Icons.star_rounded : Icons.star_outline_rounded, size: 14),
          const SizedBox(width: 6),
          Flexible(child: Text(saved ? 'Saved' : 'Watch later', maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
      ),
    );
  }
}
