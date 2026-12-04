import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';

const _credit = 'This product uses the TMDB API but is not endorsed or certified by TMDB.';

Future<void> showKeyDialog(BuildContext context, AppModel model) =>
    showDialog<void>(context: context, builder: (_) => _KeyDialog(model));

/// Takes the user's own key for the movie database.
class _KeyDialog extends StatefulWidget {
  const _KeyDialog(this.model);
  final AppModel model;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _key = TextEditingController();
  bool _checking = false;
  String _problem = '';

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_checking || _key.text.trim().isEmpty) return;
    setState(() {
      _checking = true;
      _problem = '';
    });
    try {
      await widget.model.saveKey(_key.text.trim());
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _checking = false;
          _problem = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Your TMDB API key', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              const Text('Movies and series come from The Movie Database. A free account there gives you a key:', style: TextStyle(color: muted)),
              const SizedBox(height: 6),
              const SelectableText('https://www.themoviedb.org/settings/api', style: TextStyle(color: link)),
              const SizedBox(height: 12),
              TextField(
                controller: _key,
                obscureText: true,
                autofocus: true,
                enabled: !_checking,
                decoration: const InputDecoration(hintText: 'API key or read access token'),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 8),
              const Text('It is saved on this PC, encrypted by Windows for your user.', style: TextStyle(color: muted, fontSize: 13)),
              if (_problem.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: SelectableText(_problem, style: const TextStyle(color: danger))),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                const SizedBox(width: 8),
                FilledButton(onPressed: _checking ? null : _save, child: Text(_checking ? 'Checking…' : 'Save')),
              ]),
              const SizedBox(height: 16),
              const Text(_credit, style: TextStyle(color: faint, fontSize: 12)),
            ]),
          ),
        ),
      );
}
