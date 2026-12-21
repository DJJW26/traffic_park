import 'package:flutter/material.dart';

import '../client.dart';
import '../util/colors.dart';
import '../util/demo_lot.dart';
import 'park_page.dart';

String _two(int value) => value.toString().padLeft(2, '0');
String _date(DateTime time) => time.toIso8601String().split('T').first;
String _clock(DateTime time) => '${_two(time.hour)}:${_two(time.minute)}';
DateTime _utc(String value) => DateTime.parse(value).toUtc();

class ReservePage extends StatefulWidget {
  const ReservePage({super.key, required this.client});

  final ParkClient client;

  @override
  State<ReservePage> createState() => _ReservePageState();
}

class _ReservePageState extends State<ReservePage> with WidgetsBindingObserver {
  List<DateTime> _times = [];
  DateTime? _start;
  int _hours = 1;
  Json? _availability;
  Json? _quote;
  Json? _saved;
  String? _message;
  bool _busy = false;
  bool _unknown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _quote == null &&
        _saved == null) {
      _refresh();
    }
  }

  // Use the lot's clock for the rolling seven-day window.
  Future<void> _load() async {
    final lot = await widget.client.lot();
    if (!mounted) return;
    final now = _utc(lot['server_time']);
    final limit = now.add(const Duration(days: 7));
    final open = lot['open_hour'] as int? ?? 0;
    final close = lot['close_hour'] as int? ?? 24;
    final midnight = DateTime.utc(now.year, now.month, now.day);
    _times = [
      for (var day = 0; day <= 7; day++)
        for (
          var minute = open * 60;
          minute <= (close - _hours) * 60;
          minute += 30
        )
          midnight.add(Duration(days: day, minutes: minute)),
    ]..removeWhere((t) => !t.isAfter(now) || t.isAfter(limit));
    if (_times.isEmpty) {
      _start = null;
      return;
    }
    if (!_times.contains(_start)) {
      if (_start != null) {
        _message ??=
            'Start time adjusted to the next valid option. Check the date and time.';
      }
      final previous = _start ?? now;
      _start = _times.firstWhere(
        (t) => !t.isBefore(previous),
        orElse: () => _times.last,
      );
    }
    _availability = await widget.client.availability(_start!, _hours);
  }

  // Serialize edits so a stale response never replaces a newer selection.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on ApiError catch (error) {
      if (!mounted) return;
      _message = error.message;
      if (error.code == 'unknown_result' ||
          (error.code == 'too_many_attempts' && _quote != null)) {
        _unknown = true;
      } else if (error.code == 'price_changed' && _quote != null) {
        final space = _quote!['space'] as int;
        _quote = null;
        _unknown = false;
        _availability = null;
        try {
          _quote = await widget.client.quote(space, _start!, _hours);
          _message =
              'The rate changed. Review the new total before confirming.';
        } on ApiError catch (retry) {
          _message = retry.message;
        }
      } else if (const {
        'space_taken',
        'space_closed',
        'space_not_found',
        'lot_paused',
        'invalid_time',
        'outside_hours',
      }.contains(error.code)) {
        _quote = null;
        _unknown = false;
        _availability = null;
        try {
          await _load();
        } on ApiError catch (retry) {
          _message = retry.message;
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _refresh() {
    _run(() async {
      _quote = null;
      _availability = null;
      await _load();
    });
  }

  Widget _choice<T extends Object>(
    String key,
    String label,
    T value,
    Iterable<T> values,
    String Function(T) display,
    ValueChanged<T> change,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            key: Key('reserve-$key'),
            value: value,
            isExpanded: true,
            isDense: true,
            items: [
              for (final item in values)
                DropdownMenuItem(value: item, child: Text(display(item))),
            ],
            onChanged: _busy
                ? null
                : (item) {
                    if (item == null || item == value) return;
                    change(item);
                    _refresh();
                  },
          ),
        ),
      ),
    );
  }

  List<Widget> _picker() {
    final start = _start;
    final days = _times.map(_date).toSet();
    final data = _availability;
    final spaces = (data?['spaces'] as List?)?.cast<Json>() ?? <Json>[];
    final paused = data?['paused'] == true;
    return [
      const PageHeading('Reserve a space'),
      const Text(
        'All times are UTC. Choose a start within the next seven days.',
      ),
      if (start != null) ...[
        _choice('date', 'Date', _date(start), days, (date) => date, (day) {
          final options = _times.where((t) => _date(t) == day);
          _start = options.firstWhere(
            (t) => _clock(t) == _clock(start),
            orElse: () => options.first,
          );
        }),
        _choice(
          'start',
          'Start (UTC)',
          start,
          _times.where((t) => _date(t) == _date(start)),
          _clock,
          (t) => _start = t,
        ),
      ],
      _choice(
        'duration',
        'Duration',
        _hours,
        List.generate(maxHours, (i) => i + 1),
        (h) => h == 1 ? '1 hour' : '$h hours',
        (h) => _hours = h,
      ),
      const SizedBox(height: 12),
      if (data?['server_time'] != null)
        Text('Last updated ${_clock(_utc(data!['server_time']))} UTC'),
      OutlinedButton.icon(
        key: const Key('reserve-refresh'),
        onPressed: _busy ? null : _refresh,
        icon: const Icon(Icons.refresh),
        label: Text(data == null ? 'Retry' : 'Refresh availability'),
      ),
      if (_busy)
        const LinearProgressIndicator()
      else if (start == null && _message == null)
        const Text('No times fit this duration. Try a shorter stay.')
      else if (paused)
        const Text('Reservations are paused. Please try again later.')
      else if (data != null) ...[
        const SizedBox(height: 12),
        if (!spaces.any((s) => s['status'] == 'available'))
          const Text('No spaces available. Choose another time.'),
        _grid(spaces),
      ],
    ];
  }

  String _status(Json space) => switch (space['status']) {
    'available' => 'Available',
    'reserved' => 'Reserved',
    _ => 'Closed',
  };

  Widget _grid(List<Json> spaces) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = (bounds.maxWidth / (128 * scale)).floor().clamp(1, 4);
        final width = (bounds.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final space in spaces)
              SizedBox(
                width: width,
                child: FilledButton.tonal(
                  key: Key('reserve-space-${space['number']}'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.all(10),
                    disabledForegroundColor: ink,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: space['status'] == 'available'
                      ? () => _run(() async {
                          _quote = await widget.client.quote(
                            space['number'],
                            _start!,
                            _hours,
                          );
                        })
                      : null,
                  child: Text(
                    "Space ${space['number']}\n${_status(space)}",
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _details(Json booking) {
    final saved = _saved != null;
    final cancelled = booking['cancelled_at'] != null;
    final start = _utc(booking['start']);
    final end = _utc(booking['end']);
    final text = Theme.of(context).textTheme;
    return [
      PageHeading(
        cancelled
            ? 'Booking cancelled'
            : saved
            ? 'Reservation confirmed'
            : 'Review booking',
      ),
      if (saved) ...[
        const SizedBox(height: 16),
        const Text('Booking reference'),
        SelectableText(booking['reference'], style: text.titleLarge),
      ],
      const Divider(height: 32),
      Text("Space ${booking['space']}", style: text.titleLarge),
      Text('From ${_date(start)} at ${_clock(start)} UTC'),
      Text('Until ${_date(end)} at ${_clock(end)} UTC'),
      const Divider(height: 32),
      Text("${formatUsd(booking['hourly_cents'])} per hour"),
      Text(
        "Total ${formatUsd(booking['total_cents'])}",
        style: text.headlineSmall?.copyWith(color: pine),
      ),
      const SizedBox(height: 16),
      if (cancelled)
        const Text(
          'This reservation has already been cancelled. Choose another space to book again.',
        )
      else
        const Text(
          'Show your reference to the attendant and pay on arrival. Cancel before your start time in My bookings.',
        ),
      const SizedBox(height: 20),
      if (saved)
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        )
      else ...[
        if (_unknown)
          const Text(
            'Checking reservation. Retry the same request to recover your reference.',
          ),
        FilledButton(
          key: const Key('reserve-confirm'),
          onPressed: _busy
              ? null
              : () => _run(() async {
                  _saved = await widget.client.reserve(booking);
                }),
          child: Text(
            _busy
                ? 'Checking…'
                : _unknown
                ? 'Retry'
                : 'Confirm reservation',
          ),
        ),
        if (!_unknown)
          TextButton(
            onPressed: _busy ? null : _refresh,
            child: const Text('Change selection'),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final details = _saved ?? _quote;
    return ParkPage(
      key: ValueKey(details != null),
      children: [
        if (_message != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _message!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (details == null) ..._picker() else ..._details(details),
      ],
    );
  }
}
