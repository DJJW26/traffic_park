import 'dart:async';

import 'package:flutter/material.dart';

import '../client.dart';
import '../util/colors.dart';
import '../util/demo_lot.dart';
import 'park_page.dart';

part 'staff_dialog.dart';

DateTime _utc(String raw) => DateTime.parse(raw).toUtc();
String _stamp(DateTime time) => '${time.toString().substring(0, 16)} UTC';

const _events = {
  'check_in': 'Check in',
  'check_out': 'Check out',
  'no_show': 'No-show',
  'close': 'Close space',
  'reopen': 'Reopen space',
  'pause': 'Pause bookings',
  'resume': 'Resume bookings',
};

enum _Section {
  roster('Roster'),
  closures('Closures'),
  audit('Audit')
  ;

  const _Section(this.label);
  final String label;
}

class StaffPage extends StatefulWidget {
  const StaffPage({super.key, required this.client});
  final ParkClient client;

  @override
  State<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends State<StaffPage> with WidgetsBindingObserver {
  _Section _section = _Section.roster;
  Json? _roster;
  List<Json> _audit = [];
  String? _error;
  bool _loading = false;
  bool _allDays = false;
  String _filter = '';
  static const _batchSize = 24;
  int _limit = _batchSize;
  final _elapsed = Stopwatch();
  Timer? _boundary;
  bool _dialogOpen = false;
  bool _refreshDue = false;

  bool get _locked => _loading || _error != null;
  DateTime get _now => _utc(_roster!['server_time']);
  bool get _paused => _roster!['paused'] == true;
  List<Json> get _bookings => (_roster!['bookings'] as List).cast<Json>();
  List<int> get _spaces => (_roster!['spaces'] as List).cast<int>();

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

  void _scheduleRefresh() {
    final now = _now;
    var next = DateTime.utc(now.year, now.month, now.day + 1);
    for (final row in [
      ..._bookings,
      ...(_roster!['closures'] as List).cast<Json>(),
    ]) {
      for (final field in ['start', 'end']) {
        final time = _utc(row[field]);
        if (time.isAfter(now) && time.isBefore(next)) next = time;
      }
    }
    _boundary = Timer(next.difference(now), _load);
  }

  // Retrying a failed refresh must never resubmit a staff action.
  Future<void> _load({Future<void> Function()? change}) async {
    if (_loading) return;
    if (_dialogOpen) {
      _refreshDue = true;
      return;
    }
    _boundary?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (change != null) await change();
      if (!mounted) return;
      final roster = await widget.client.roster();
      if (!mounted) return;
      _roster = roster;
      _elapsed
        ..reset()
        ..start();
      if (_section == _Section.audit) _audit = await widget.client.audit();
      if (mounted) _scheduleRefresh();
    } on ApiError catch (error) {
      _error = error.message;
      if (error.code == 'forbidden' || error.code == 'unauthorized') {
        _roster = null;
        _audit = [];
      }
      if (mounted && change != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirm({
    required String title,
    required String detail,
    required Future<void> Function(_Decision) apply,
    bool reason = true,
    bool closure = false,
  }) async {
    if (_locked || _dialogOpen) return;
    _dialogOpen = true;
    final decision = await showDialog<_Decision>(
      context: context,
      builder: (_) => _StaffDialog(
        title: title,
        detail: detail,
        reason: reason,
        now: _now.add(_elapsed.elapsed),
        spaces: closure ? _spaces : null,
      ),
    );
    _dialogOpen = false;
    if (!mounted) return;
    if (decision != null || _refreshDue) {
      _refreshDue = false;
      await _load(change: decision == null ? null : () => apply(decision));
    }
  }

  void _togglePause() {
    final pause = !_paused;
    _confirm(
      title: pause ? 'Pause bookings' : 'Resume bookings',
      detail: pause
          ? 'Stop new reservations across the lot. Existing bookings stay valid.'
          : 'Allow drivers to reserve open spaces again.',
      apply: (d) => widget.client.setPaused(pause, d.reason),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ParkPage(
      children: [
        const PageHeading('Staff desk'),
        if (_roster != null) ...[
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: ink,
              borderRadius: BorderRadius.circular(18),
            ),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _paused ? 'Bookings paused' : 'Bookings open',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: mint,
                    fontSize: 20,
                  ),
                ),
                Text(
                  'Last updated ${_stamp(_now)}',
                  style: const TextStyle(color: Colors.white),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  key: const Key('staff-pause'),
                  onPressed: _locked ? null : _togglePause,
                  child: Text(_paused ? 'Resume bookings' : 'Pause bookings'),
                ),
              ],
            ),
          ),
        ],
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        OutlinedButton.icon(
          key: const Key('staff-refresh'),
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
          label: Text(_error == null ? 'Refresh' : 'Retry'),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_roster != null) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final tab in _Section.values)
                ChoiceChip(
                  key: Key('staff-${tab.name}'),
                  label: Text(tab.label),
                  selected: _section == tab,
                  onSelected: _loading
                      ? null
                      : (_) {
                          if (_section == tab) return;
                          setState(() {
                            _section = tab;
                            _filter = '';
                            _limit = _batchSize;
                            _audit = [];
                          });
                          _load();
                        },
                ),
            ],
          ),
          const SizedBox(height: 16),
          ...switch (_section) {
            _Section.roster => _today(),
            _Section.closures => _closures(),
            _Section.audit => _log(),
          },
        ],
      ],
    );
  }

  List<Widget> _today() {
    final overdue = _bookings
        .where((row) => row['status'] == 'overdue')
        .map((row) => row['space'])
        .toSet();
    final today = _now;
    final number = int.tryParse(_filter);
    final visible = _bookings
        .where((row) {
          if (!_allDays &&
              row['status'] != 'overdue' &&
              !DateUtils.isSameDay(_utc(row['start']), today)) {
            return false;
          }
          // References contain random digits. A numeric search selects one space.
          if (number != null) return number == row['space'];
          return (row['reference'] as String).toLowerCase().contains(_filter);
        })
        .take(_limit + 1)
        .toList();
    return [
      Text(
        _allDays ? 'All scheduled visits' : 'Today',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (overdue.isNotEmpty)
        Semantics(
          liveRegion: true,
          child: Text(
            'Overdue parking at ${overdue.map((space) => "Space $space").join(", ")}. Check the space before admitting another driver.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('staff-filter'),
        decoration: const InputDecoration(
          labelText: 'Space or reference',
          border: OutlineInputBorder(),
        ),
        onChanged: (value) => setState(() {
          _filter = value.trim().toLowerCase();
          _limit = _batchSize;
        }),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: FilterChip(
          key: const Key('staff-all-days'),
          label: const Text('Include future'),
          selected: _allDays,
          onSelected: (value) => setState(() {
            _allDays = value;
            _limit = _batchSize;
          }),
        ),
      ),
      if (!_locked && visible.isEmpty)
        Text(_filter.isEmpty ? 'No visits scheduled.' : 'No matching visits.'),
      for (final booking in visible.take(_limit)) _booking(booking),
      if (visible.length > _limit)
        OutlinedButton(
          onPressed: () => setState(() => _limit += _batchSize),
          child: const Text('Show more visits'),
        ),
    ];
  }

  Widget _booking(Json b) {
    final status = b['status'] as String;
    const labels = {
      'upcoming': 'Upcoming',
      'due': 'Arrival due',
      'present': 'Parked',
      'overdue': 'Overdue',
      'departed': 'Departed',
      'missed': 'Missed arrival',
      'no_show': 'No-show',
    };
    final text = Theme.of(context).textTheme;
    return Card.filled(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              children: [
                Text("Space ${b['space']}", style: text.titleLarge),
                Text(
                  labels[status] ?? status,
                  style: text.titleMedium?.copyWith(
                    color: status == 'overdue'
                        ? Theme.of(context).colorScheme.error
                        : pine,
                  ),
                ),
              ],
            ),
            Text(b['reference'], style: text.titleMedium),
            Text("From ${_stamp(_utc(b['start']))}"),
            Text("Until ${_stamp(_utc(b['end']))}"),
            Text("Total ${formatUsd(b['total_cents'])}"),
            Wrap(
              spacing: 8,
              children: [
                if (status == 'due') _visit(b, 'check_in'),
                if (status == 'present' || status == 'overdue')
                  _visit(b, 'check_out'),
                if (status == 'due' || status == 'missed') _visit(b, 'no_show'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _visit(Json booking, String event) {
    final check = switch (event) {
      'check_in' =>
        'I verified the driver’s reference and checked that this space is clear.',
      'check_out' => 'I checked the space and confirmed the vehicle has left.',
      _ => 'I checked the space and confirmed the driver has not arrived.',
    };
    return OutlinedButton(
      key: Key("staff-$event-${booking['id']}"),
      onPressed: _locked
          ? null
          : () => _confirm(
              title: _events[event]!,
              detail:
                  "Space ${booking['space']} · ${booking['reference']}\n\n$check",
              reason: false,
              apply: (_) => widget.client.visit(booking['id'], event),
            ),
      child: Text(_events[event]!),
    );
  }

  List<Widget> _closures() {
    final rows = (_roster!['closures'] as List).cast<Json>();
    return [
      FilledButton(
        key: const Key('staff-close'),
        onPressed: _locked || _spaces.isEmpty
            ? null
            : () => _confirm(
                title: 'Close space',
                detail:
                    'Confirm the space is clear. Existing bookings cannot be displaced.',
                closure: true,
                apply: (d) => widget.client.closeSpace(
                  d.space!,
                  d.start,
                  d.end,
                  d.reason,
                ),
              ),
        child: const Text('Close a space'),
      ),
      if (rows.isEmpty && !_locked)
        const Text('No active or scheduled closures.'),
      for (final row in rows) ...[
        const Divider(height: 32),
        Text(
          "Space ${row['space']}",
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text("From ${_stamp(_utc(row['start']))}"),
        Text("Until ${_stamp(_utc(row['end']))}"),
        Text(row['reason']),
        OutlinedButton(
          key: Key("staff-reopen-${row['id']}"),
          onPressed: _locked
              ? null
              : () => _confirm(
                  title: "Reopen space ${row['space']}",
                  detail:
                      'Remove this closure. Check that the space is safe to use.',
                  apply: (d) => widget.client.reopen(row['id'], d.reason),
                ),
          child: const Text('Reopen'),
        ),
      ],
    ];
  }

  List<Widget> _log() => [
    Text('Recent activity', style: Theme.of(context).textTheme.titleLarge),
    if (!_locked && _audit.isEmpty) const Text('No staff actions recorded.'),
    for (final entry in _audit) ...[
      const Divider(height: 24),
      Text(
        _events[entry['action']] ?? entry['action'],
        style: Theme.of(context).textTheme.titleMedium,
      ),
      Text(entry['actor']),
      Text(_stamp(_utc(entry['at']))),
      if (entry['space'] != null) Text("Space ${entry['space']}"),
      if (entry['reference'] != null) Text(entry['reference']),
      if (entry['reason'] != null) Text(entry['reason']),
    ],
  ];
}
