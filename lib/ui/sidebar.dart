import 'package:flutter/material.dart';

import '../model.dart';
import '../theme.dart';

class Sidebar extends StatelessWidget {
  const Sidebar(this.model, {super.key});
  final AppModel model;

  Widget _head(String title, String action, VoidCallback onPressed) => Row(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(title, style: const TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ),
        TextButton(onPressed: onPressed, child: Text(action, style: const TextStyle(fontSize: 12))),
      ]);

  Widget _section(Section? section) {
    final selected = model.section?.id == section?.id;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: TextButton(
        style: TextButton.styleFrom(
          alignment: Alignment.centerLeft,
          minimumSize: const Size.fromHeight(44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          foregroundColor: selected ? Colors.white : const Color(0xFFB4BDCB),
          backgroundColor: selected ? chosen : Colors.transparent,
        ),
        onPressed: () => model.chooseSection(section),
        child: Text(section?.label ?? 'All sections'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      decoration: const BoxDecoration(border: Border(right: BorderSide(color: line))),
      child: ListView(padding: const EdgeInsets.all(14), children: [
        if (model.recent.isNotEmpty) ...[
          _head('Recent searches', 'Clear', model.clearRecent),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final text in model.recent)
              InputChip(
                label: Text(text, overflow: TextOverflow.ellipsis),
                backgroundColor: panel,
                side: const BorderSide(color: outline),
                deleteButtonTooltipMessage: 'Remove $text',
                onPressed: () => model.runSearch(text),
                onDeleted: () => model.removeRecent(text),
              ),
          ]),
          const Divider(height: 25, color: line),
        ],
        _head('My sections', 'Edit', () => showDialog<void>(context: context, builder: (_) => SectionPicker(model))),
        _section(null),
        for (final section in model.sections) _section(section),
        if (model.sections.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Press Edit to pick movie and series genres.', style: TextStyle(color: muted, fontSize: 13)),
          ),
      ]),
    );
  }
}

class SectionPicker extends StatefulWidget {
  const SectionPicker(this.model, {super.key});
  final AppModel model;

  @override
  State<SectionPicker> createState() => _SectionPickerState();
}

class _SectionPickerState extends State<SectionPicker> {
  late final _chosen = {for (final s in widget.model.sections) s.id};
  late final Future<List<Section>> _tree = widget.model.loadTree();
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: FutureBuilder<List<Section>>(
            future: _tree,
            builder: (context, snapshot) {
              final filter = _filter.trim().toLowerCase();
              final shown = [for (final s in snapshot.data ?? <Section>[]) if (s.label.toLowerCase().contains(filter)) s];
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Choose your sections', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                TextField(
                  decoration: const InputDecoration(hintText: 'Filter sections'),
                  onChanged: (text) => setState(() => _filter = text),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: snapshot.hasError
                      ? Text('${snapshot.error}', style: const TextStyle(color: muted))
                      : !snapshot.hasData
                          ? const Text('Loading the genres…', style: TextStyle(color: muted))
                          : ListView.builder(
                              itemCount: shown.length,
                              itemBuilder: (context, i) {
                                final section = shown[i];
                                return CheckboxListTile(
                                  dense: true,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  contentPadding: EdgeInsets.only(left: section.sub ? 32 : 8),
                                  title: Text(section.name, style: TextStyle(fontWeight: section.sub ? FontWeight.w400 : FontWeight.w600)),
                                  value: _chosen.contains(section.id),
                                  onChanged: (on) => setState(() => on! ? _chosen.add(section.id) : _chosen.remove(section.id)),
                                );
                              },
                            ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: Text('${_chosen.length} selected', style: const TextStyle(color: muted))),
                  OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: !snapshot.hasData
                        ? null
                        : () {
                            widget.model.saveSections(_chosen);
                            Navigator.pop(context);
                          },
                    child: const Text('Save'),
                  ),
                ]),
              ]);
            },
          ),
        ),
      ),
    );
  }
}
