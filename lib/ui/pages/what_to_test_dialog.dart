import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/asc_client.dart';
import '../../api/models.dart';
import '../../api/testflight.dart';

/// Edits a build's What to Test notes, as on the build's TestFlight page in App Store Connect. Pops true when saved.
class WhatToTestDialog extends StatefulWidget {
  const WhatToTestDialog({super.key, required this.client, required this.appId, required this.buildId, required this.title});
  final AscClient client;
  final String appId;
  final String buildId;

  /// e.g. "1.1.17 (3)".
  final String title;

  @override
  State<WhatToTestDialog> createState() => _WhatToTestDialogState();
}

class _Entry {
  _Entry(this.locale, this.id, String text) : original = text, controller = TextEditingController(text: text);
  final String locale;
  final String? id; // null: no entry in this language yet, saving creates it
  final String original;
  final TextEditingController controller;
  bool get changed => controller.text != original;
}

class _WhatToTestDialogState extends State<WhatToTestDialog> {
  List<_Entry>? _entries;
  String? _locale;
  Object? _loadError;
  String? _saveError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final e in _entries ?? const <_Entry>[]) {
      e.controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<Object?>([loadWhatToTest(widget.client, widget.buildId), loadPrimaryLocale(widget.client, widget.appId)]);
      final locs = r[0]! as List<Resource>;
      final primary = r[1] as String? ?? 'en-US';
      final entries = [for (final l in locs) _Entry(l.str('locale') ?? primary, l.id, l.str('whatsNew') ?? '')];
      if (entries.isEmpty) entries.add(_Entry(primary, null, ''));
      entries.sort((a, b) => a.locale == primary ? -1 : (b.locale == primary ? 1 : a.locale.compareTo(b.locale)));
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _locale = entries.first.locale;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  _Entry? get _current => _entries?.where((e) => e.locale == _locale).firstOrNull;

  Future<void> _save() async {
    final changed = _entries!.where((e) => e.changed).toList();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      for (final e in changed) {
        await saveWhatToTest(
          widget.client,
          buildId: widget.buildId,
          localizationId: e.id,
          locale: e.locale,
          text: e.controller.text.trim(),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on AscException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final entries = _entries;
    final cur = _current;
    final over = entries?.any((e) => e.controller.text.trim().length > whatToTestMax) ?? false;
    final dirty = entries?.any((e) => e.changed) ?? false;
    final Widget body;
    if (_loadError != null) {
      body = SelectableText('$_loadError', style: TextStyle(color: t.colorScheme.error));
    } else if (entries == null || cur == null) {
      body = const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()));
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Testers see this in TestFlight for this build: what changed and what to try.',
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          if (entries.length > 1) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _locale,
                decoration: const InputDecoration(labelText: 'Language'),
                items: [for (final e in entries) DropdownMenuItem(value: e.locale, child: Text('${e.locale}${e.changed ? ' •' : ''}'))],
                onChanged: (v) => setState(() => _locale = v),
              ),
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            key: ValueKey(cur.locale),
            controller: cur.controller,
            autofocus: true,
            minLines: 6,
            maxLines: 14,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: entries.length > 1 ? 'What to Test (${cur.locale})' : 'What to Test',
              hintText: 'e.g. New checkout flow. Please try buying a plan and restoring it on a second device.',
              alignLabelWithHint: true,
              helperText: '${cur.controller.text.trim().length} / $whatToTestMax characters',
              errorText: cur.controller.text.trim().length > whatToTestMax ? 'Apple allows $whatToTestMax characters.' : null,
            ),
          ),
          if (_saveError != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SelectableText(_saveError!, style: TextStyle(color: t.colorScheme.error)),
            ),
        ],
      );
    }
    return AlertDialog(
      title: Text('What to Test · ${widget.title}'),
      content: SizedBox(width: 560, child: SingleChildScrollView(child: body)),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: dirty && !over && !_saving ? _save : null,
          child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'),
        ),
      ],
    );
  }
}
