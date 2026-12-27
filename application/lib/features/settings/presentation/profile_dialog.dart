import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/profile.dart';

String _dateText(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Edit the profile: name, date of birth, height and level (weight comes from the latest weigh-in). Saving writes a new profile version on the phone;
/// it syncs when the server is reachable. Nothing is saved when a value is out of range.
Future<void> showProfileDialog(BuildContext context, Profile? current) {
  return showDialog<void>(context: context, builder: (_) => _ProfileDialog(current));
}

class _ProfileDialog extends ConsumerStatefulWidget {
  const _ProfileDialog(this.current);
  final Profile? current;

  @override
  ConsumerState<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends ConsumerState<_ProfileDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.current?.name ?? '');
  late final TextEditingController _dob = TextEditingController(text: widget.current?.dateOfBirth ?? '');
  late final TextEditingController _height = TextEditingController(text: _num(widget.current?.heightCm));
  late String? _level = widget.current?.level;
  late String? _sex = widget.current?.sex;
  String? _error;
  bool _busy = false;

  static String _num(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  @override
  void dispose() {
    _name.dispose();
    _dob.dispose();
    _height.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(_dob.text) ?? DateTime(now.year - 25, now.month, now.day);
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 110),
      lastDate: now,
    );
    if (d != null) setState(() => _dob.text = _dateText(d));
  }

  Future<void> _save() async {
    double? parse(TextEditingController c) => c.text.trim().isEmpty ? null : double.tryParse(c.text.trim());
    final h = parse(_height);
    if (_height.text.trim().isNotEmpty && h == null) {
      setState(() => _error = 'Height must be a number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(profileServiceProvider)
          .save(
            name: _name.text,
            dateOfBirth: _dob.text.trim().isEmpty ? null : _dob.text.trim(),
            heightCm: h,
            level: _level,
            sex: _sex,
            clearSex: _sex == null && widget.current?.sex != null,
          );
      if (mounted) Navigator.of(context).pop();
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    const numeric = TextInputType.numberWithOptions(decimal: true);
    final filter = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    return AlertDialog(
      title: const Text('Edit profile'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('profile-name'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Name', counterText: ''),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('profile-dob'),
              controller: _dob,
              readOnly: true,
              onTap: _pickDate,
              decoration: const InputDecoration(labelText: 'Date of birth', suffixIcon: Icon(Icons.calendar_today)),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('profile-height'),
              controller: _height,
              keyboardType: numeric,
              inputFormatters: filter,
              decoration: const InputDecoration(labelText: 'Height (cm)'),
            ),
            const SizedBox(height: 12),
            Text('Level', style: TextStyle(color: p.muted, fontSize: 14)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final l in Profile.levels)
                  ChoiceChip(
                    key: Key('profile-level-$l'),
                    label: Text('${l[0].toUpperCase()}${l.substring(1)}'),
                    selected: _level == l,
                    onSelected: (_) => setState(() => _level = l),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Sex (optional)', style: TextStyle(color: p.muted, fontSize: 14)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('profile-sex-M'),
                  label: const Text('Male'),
                  selected: _sex == 'M',
                  onSelected: (_) => setState(() => _sex = 'M'),
                ),
                ChoiceChip(
                  key: const Key('profile-sex-F'),
                  label: const Text('Female'),
                  selected: _sex == 'F',
                  onSelected: (_) => setState(() => _sex = 'F'),
                ),
                ChoiceChip(
                  key: const Key('profile-sex-none'),
                  label: const Text('Not set'),
                  selected: _sex == null,
                  onSelected: (_) => setState(() => _sex = null),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, key: const Key('profile-error'), style: TextStyle(color: p.red, fontSize: 14)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(key: const Key('profile-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
