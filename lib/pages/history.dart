import 'dart:async';

import 'package:flutter/material.dart';

import '../client.dart';
import '../util/demo_lot.dart';
import 'park_page.dart';

enum _View {
  upcoming('Upcoming'),
  current('Current'),
  past('Past'),
  cancelled('Cancelled')
  ;

  const _View(this.label);
  final String label;
}

DateTime _utc(String value) => DateTime.parse(value).toUtc();
String _stamp(DateTime time) => '${time.toString().substring(0, 16)} UTC';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.client});

  final ParkClient client;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> with WidgetsBindingObserver {
  _View _view = _View.upcoming;
  List<Json> _bookings = [];
  DateTime? _updated;
  Timer? _boundary;
  String? _error;
  bool _busy = false;
  bool _dialogOpen = false;
  bool _refreshDue = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    _boundary?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  _View _status(Json booking) {
    if (booking['cancelled_at'] != null) return _View.cancelled;
    if (_utc(booking['start']).isAfter(_updated!)) return _View.upcoming;
    if (_utc(booking['end']).isAfter(_updated!)) return _View.current;
    return _View.past;
  }

  Future<void> _load({String? cancelId}) async {
    if (_dialogOpen) {
      _refreshDue = true;
      return;
    }
    if (_busy) return;
    _boundary?.cancel();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (cancelId != null) {
        final saved = await widget.client.cancel(cancelId);
        if (!mounted) return;
        _bookings = [
          for (final b in _bookings) b['id'] == cancelId ? saved : b,
        ];
        _view = _View.cancelled;
      }
      final bookings = await widget.client.history();
      final now = _utc((await widget.client.lot())['server_time']);
      if (!mounted) return;
      _updated = now;
      _bookings = bookings;
      // Update an open page when a booking starts or ends, using the lot clock.
      final boundaries = [
        for (final b in bookings)
          if (b['cancelled_at'] == null)
            for (final field in ['start', 'end']) _utc(b[field]),
      ]..removeWhere((time) => !time.isAfter(now));
      if (boundaries.isNotEmpty) {
        boundaries.sort();
        _boundary = Timer(boundaries.first.difference(now), _load);
      }
    } on ApiError catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(Json booking) async {
    _dialogOpen = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this booking?'),
        content: Text(
          "Space ${booking['space']} · ${booking['reference']}\n"
          "Starts ${_stamp(_utc(booking['start']))}. This will release your space.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep booking'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm cancellation'),
          ),
        ],
      ),
    );
    _dialogOpen = false;
    if (mounted && (ok == true || _refreshDue)) {
      _refreshDue = false;
      await _load(cancelId: ok == true ? booking['id'] : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final visible = _bookings.where((b) => _status(b) == _view).toList()
      ..sort((a, b) => _utc(a['start']).compareTo(_utc(b['start'])));
    return ParkPage(
      children: [
        const PageHeading('My bookings'),
        if (_updated != null) Text('Last updated ${_stamp(_updated!)}'),
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _load,
          icon: const Icon(Icons.refresh),
          label: Text(_error == null ? 'Refresh' : 'Retry'),
        ),
        if (_busy) const LinearProgressIndicator(),
        Wrap(
          spacing: 8,
          children: [
            for (final tab in _View.values)
              ChoiceChip(
                label: Text(tab.label),
                selected: _view == tab,
                onSelected: (_) => setState(() => _view = tab),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (visible.isEmpty && !_busy && _error == null)
          Text('No ${_view.label.toLowerCase()} bookings.'),
        for (final b
            in _view == _View.past || _view == _View.cancelled
                ? visible.reversed
                : visible) ...[
          Text("Space ${b['space']}", style: text.titleLarge),
          SelectableText(b['reference'], style: text.titleMedium),
          Text("From ${_stamp(_utc(b['start']))}"),
          Text("Until ${_stamp(_utc(b['end']))}"),
          Text("Booking total ${formatUsd(b['total_cents'])}"),
          if (_view == _View.upcoming)
            TextButton(
              key: Key("cancel-${b['id']}"),
              onPressed: _busy || _error != null ? null : () => _confirm(b),
              child: const Text('Cancel booking'),
            ),
          const Divider(height: 32),
        ],
      ],
    );
  }
}
