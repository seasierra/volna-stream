import 'package:flutter/material.dart';

import '../theme.dart';

/// A box to paste a magnet link into.
class MagnetField extends StatefulWidget {
  const MagnetField(this.add, {this.enabled = true, super.key});

  /// Takes the link; returns what was wrong with it, or null.
  final Future<String?> Function(String link) add;
  final bool enabled;

  @override
  State<MagnetField> createState() => _MagnetFieldState();
}

class _MagnetFieldState extends State<MagnetField> {
  final _link = TextEditingController();
  bool _adding = false;
  String _problem = '';

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_adding || !widget.enabled || _link.text.trim().isEmpty) return;
    setState(() {
      _adding = true;
      _problem = '';
    });
    final problem = await widget.add(_link.text);
    if (!mounted) return;
    setState(() {
      _adding = false;
      _problem = problem ?? '';
      if (problem == null) _link.clear();
    });
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _link,
              enabled: widget.enabled && !_adding,
              decoration: const InputDecoration(hintText: 'Paste a magnet link'),
              onSubmitted: (_) => _add(),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: widget.enabled && !_adding ? _add : null, child: const Text('Add magnet')),
        ]),
        if (_adding) const Padding(padding: EdgeInsets.only(top: 8), child: Text("Fetching the torrent's contents…", style: TextStyle(color: muted))),
        if (_problem.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: SelectableText(_problem, style: const TextStyle(color: muted))),
      ]);
}
