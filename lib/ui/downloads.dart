import 'dart:async';

import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';
import 'magnet_field.dart';

class Downloads extends StatefulWidget {
  const Downloads(this.model, {super.key});
  final AppModel model;

  @override
  State<Downloads> createState() => _DownloadsState();
}

class _DownloadsState extends State<Downloads> {
  List<Json>? _items;
  String _folder = '';
  String _error = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final answer = await widget.model.backend.call('downloads') as Json;
      if (!mounted) return;
      setState(() {
        _folder = answer['folder'] as String;
        _items = (answer['items'] as List).cast<Json>();
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _act(String command, Map<String, Object?> args) async {
    try {
      await widget.model.backend.call(command, args);
      // A removed torrent can no longer be played.
      if (command == 'remove' && widget.model.player.now?.torrent == args['torrent']) await widget.model.player.stop();
      if (command == 'remove') widget.model.forgetTorrent(args['torrent'] as int);
      if (mounted) setState(() => _error = '');
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return ListView(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20), children: [
      Row(children: [
        Expanded(
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
            const Text('Downloads', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            if (items != null) Text(items.length == 1 ? '1 torrent' : '${items.length} torrents', style: const TextStyle(color: muted)),
          ]),
        ),
        OutlinedButton(onPressed: widget.model.toggleDownloads, child: const Text('Back to titles')),
      ]),
      const SizedBox(height: 14),
      MagnetField((link) async {
        final problem = await widget.model.addMagnet(link);
        if (mounted) await _refresh();
        return problem;
      }),
      const SizedBox(height: 14),
      if (_error.isNotEmpty) SelectableText(_error, style: const TextStyle(color: muted)),
      if (items != null && items.isEmpty) const Text('Nothing downloaded yet.', style: TextStyle(color: muted)),
      for (final item in items ?? const <Json>[])
        DownloadCard(widget.model, item, _act, key: ValueKey(item['torrent'])),
      if (_folder.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 14), child: SelectableText('Saved in $_folder', style: const TextStyle(color: muted, fontSize: 12))),
    ]);
  }
}

class DownloadCard extends StatefulWidget {
  const DownloadCard(this.model, this.item, this.act, {super.key});
  final AppModel model;
  final Json item;
  final Future<void> Function(String, Map<String, Object?>) act;

  @override
  State<DownloadCard> createState() => _DownloadCardState();
}

class _DownloadCardState extends State<DownloadCard> {
  Files? _files;
  String _error = '';

  int get _torrent => widget.item['torrent'] as int;

  Future<void> _toggleFiles() async {
    if (_files != null) return setState(() => _files = null);
    try {
      final files = Files(await widget.model.backend.call('files', {'torrent': _torrent}) as Json);
      if (mounted) setState(() => _files = files);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final state = item['state'] as String;
    final done = item['done'] as int, total = item['total'] as int;
    final paused = state == 'paused';
    var status = const {'initializing': 'Checking files', 'paused': 'Paused', 'error': 'Error', 'live': 'Active'}[state] ?? state;
    if (state == 'live' && total > 0 && done >= total) status = 'Sharing';
    final parts = [
      status,
      total > 0 ? '${formatSize(done)} of ${formatSize(total)}' : 'No files selected',
      'shared ${formatSize(item['uploaded'] as int)}',
      if (state == 'live') '↓ ${formatSize(item['down_speed'] as int)}/s',
      if (state == 'live') '↑ ${formatSize(item['up_speed'] as int)}/s',
      if (item['error'] != null) '${item['error']}',
      if (_error.isNotEmpty) _error,
    ];
    final files = _files;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: panel, border: Border.all(color: line), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(item['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: total > 0 ? done / total : 0, backgroundColor: line, semanticsLabel: 'Progress of ${item['name']}'),
        const SizedBox(height: 8),
        Text(parts.join(' · '), style: const TextStyle(color: muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: _toggleFiles, child: Text(files == null ? 'Show files' : 'Hide files')),
          OutlinedButton(
            onPressed: () => widget.act('set_paused', {'torrent': _torrent, 'paused': !paused}),
            child: Text(paused ? 'Resume' : 'Pause'),
          ),
          ConfirmButton('Remove', 'Confirm: remove, keep files', () => widget.act('remove', {'torrent': _torrent, 'deleteFiles': false})),
          ConfirmButton('Delete files', 'Confirm: delete for good', () => widget.act('remove', {'torrent': _torrent, 'deleteFiles': true})),
        ]),
        if (files != null) ...[
          const SizedBox(height: 8),
          if (files.files.isEmpty) const Text('No video files.', style: TextStyle(color: muted)),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final file in files.files)
              OutlinedButton(
                onPressed: () => widget.model.playFile(_torrent, file),
                child: Text('▶ ${file.name} (${formatSize(file.size)})'),
              ),
          ]),
        ],
      ]),
    );
  }
}

/// A button that has to be pressed twice, so nothing is removed by a stray click.
class ConfirmButton extends StatefulWidget {
  const ConfirmButton(this.label, this.confirm, this.action, {this.builder, super.key});
  final String label, confirm;

  /// Null disables the button.
  final VoidCallback? action;

  /// Draws the button some other way, given what it should say now.
  final Widget Function(String label, bool armed, VoidCallback? press)? builder;

  @override
  State<ConfirmButton> createState() => _ConfirmButtonState();
}

class _ConfirmButtonState extends State<ConfirmButton> {
  Timer? _armed;

  void _press() {
    final armed = _armed;
    if (armed == null) {
      setState(() => _armed = Timer(const Duration(seconds: 4), () => setState(() => _armed = null)));
    } else {
      armed.cancel();
      setState(() => _armed = null);
      widget.action?.call();
    }
  }

  @override
  void dispose() {
    _armed?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final armed = _armed != null && widget.action != null;
    final onPressed = widget.action == null ? null : _press;
    final label = armed ? widget.confirm : widget.label;
    final builder = widget.builder;
    if (builder != null) return builder(label, armed, onPressed);
    final style = armed ? OutlinedButton.styleFrom(foregroundColor: danger, side: const BorderSide(color: danger)) : null;
    return OutlinedButton(style: style, onPressed: onPressed, child: Text(label));
  }
}
