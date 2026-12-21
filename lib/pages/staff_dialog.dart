part of 'staff.dart';

typedef _Decision = ({
  String reason,
  int? space,
  DateTime? start,
  DateTime end,
});

class _StaffDialog extends StatefulWidget {
  const _StaffDialog({
    required this.title,
    required this.detail,
    required this.reason,
    required this.spaces,
    required this.now,
  });

  final String title;
  final String detail;
  final bool reason;
  final List<int>? spaces;
  final DateTime now;

  @override
  State<_StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends State<_StaffDialog> {
  String _reason = '';
  late int? _space = widget.spaces?.first;
  DateTime? _start;
  late DateTime _end = widget.now.add(const Duration(hours: 1));

  Future<void> _pick({required bool start}) async {
    final now = widget.now;
    final initial = start ? _start ?? now.add(const Duration(hours: 1)) : _end;
    // The pickers use calendar fields. Interpret the chosen wall time as UTC.
    final day = await showDatePicker(
      context: context,
      helpText: start ? 'Start date (UTC)' : 'End date (UTC)',
      initialDate: initial,
      firstDate: now,
      lastDate: DateTime(9999, 12, 31),
      currentDate: now,
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      helpText: start ? 'Start time (UTC)' : 'End time (UTC)',
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    final value = DateTime.utc(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (start) {
        _start = value;
        if (!_end.isAfter(value)) _end = value.add(const Duration(hours: 1));
      } else {
        _end = value;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final timesValid =
        (_start == null || _start!.isAfter(widget.now)) &&
        _end.isAfter(_start ?? widget.now);
    final ready = timesValid && (!widget.reason || _reason.isNotEmpty);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Text(widget.detail),
              if (widget.spaces != null) ...[
                DropdownButton<int>(
                  key: const Key('staff-space'),
                  value: _space,
                  isExpanded: true,
                  itemHeight: null,
                  items: [
                    for (final space in widget.spaces!)
                      DropdownMenuItem(
                        value: space,
                        child: Text('Space $space'),
                      ),
                  ],
                  onChanged: (space) => setState(() => _space = space),
                ),
                OutlinedButton(
                  key: const Key('staff-start'),
                  onPressed: () => _pick(start: true),
                  child: Text(
                    _start == null
                        ? 'Start now · Change'
                        : 'Start ${_stamp(_start!)}',
                  ),
                ),
                if (_start != null)
                  TextButton(
                    onPressed: () => setState(() => _start = null),
                    child: const Text('Start now'),
                  ),
                OutlinedButton(
                  key: const Key('staff-end'),
                  onPressed: () => _pick(start: false),
                  child: Text('End ${_stamp(_end)}'),
                ),
                if (!timesValid)
                  Text(
                    'Choose a future start or start now, then a later end.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
              if (widget.reason) ...[
                const SizedBox(height: 16),
                TextField(
                  key: const Key('staff-reason'),
                  decoration: const InputDecoration(
                    labelText: 'Reason',
                    border: OutlineInputBorder(),
                  ),
                  maxLength: 240,
                  maxLines: 3,
                  minLines: 1,
                  onChanged: (reason) =>
                      setState(() => _reason = reason.trim()),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('staff-confirm'),
                onPressed: ready
                    ? () => Navigator.pop<_Decision>(context, (
                        reason: _reason,
                        space: _space,
                        start: _start,
                        end: _end,
                      ))
                    : null,
                child: Text(widget.reason ? 'Confirm' : 'I confirm'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
