import 'package:flutter/material.dart';

import '../client.dart';
import '../util/colors.dart';
import '../util/demo_lot.dart';
import 'history.dart';
import 'park_page.dart';
import 'reserve.dart';
import 'staff.dart';

class DriverHome extends StatefulWidget {
  const DriverHome({super.key, required this.client});

  final ParkClient client;

  @override
  State<DriverHome> createState() => _DriverHomeState();
}

class _DriverHomeState extends State<DriverHome> with WidgetsBindingObserver {
  late Future<Json> _lot = _dashboard();
  bool _checking = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      _notice = null;
      _reload();
    }
  }

  Future<Json> _dashboard() async {
    final client = widget.client;
    final lot = await client.lot();
    final pending = await client.pending();
    final history = await client.history();
    final now = DateTime.parse(lot['server_time']);
    final active =
        history
            .where(
              (b) =>
                  b['cancelled_at'] == null &&
                  DateTime.parse(b['end']).isAfter(now),
            )
            .toList()
          ..sort(
            (a, b) => DateTime.parse(
              a['start'],
            ).compareTo(DateTime.parse(b['start'])),
          );
    return {...lot, 'pending': pending, 'next': active.firstOrNull};
  }

  void _reload() => setState(() => _lot = _dashboard());

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final result = await widget.client.recover();
      _notice = result['cancelled_at'] == null
          ? "Reservation confirmed · ${result['reference']}"
          : "Already cancelled · ${result['reference']}";
    } on ApiError catch (error) {
      _notice = error.message;
    } finally {
      _checking = false;
      if (mounted) _reload();
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    _notice = null;
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    return ParkPage(
      children: [
        PageHeading('Hello, ${client.username}'),
        const SizedBox(height: 20),
        if (client.isStaff) ...[
          FilledButton.icon(
            key: const Key('staff'),
            icon: const Icon(Icons.badge_outlined),
            label: const Text('Manage lot'),
            onPressed: () => _open(StaffPage(client: client)),
          ),
          const SizedBox(height: 16),
        ],
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(_notice!),
          ),
        FutureBuilder<Json>(
          future: _lot,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Column(
                children: [
                  Text(snapshot.error.toString()),
                  OutlinedButton(
                    onPressed: _reload,
                    child: const Text('Retry'),
                  ),
                ],
              );
            }
            if (snapshot.connectionState != ConnectionState.done ||
                !snapshot.hasData) {
              return const LinearProgressIndicator();
            }
            final lot = snapshot.requireData;
            String hour(int h) => '${h.toString().padLeft(2, '0')}:00';
            final paused = lot['paused'] == true;
            final Json? pending = lot['pending'];
            final Json? next = lot['next'];
            String when(Json item) =>
                "${DateTime.parse(item['start']).toUtc().toString().substring(0, 16)} UTC";
            return Container(
              decoration: BoxDecoration(
                color: ink,
                borderRadius: BorderRadius.circular(22),
              ),
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    lot['name'],
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${hour(lot['open_hour'])} – ${hour(lot['close_hour'])} UTC\n${formatUsd(lot['hourly_cents'])} per hour',
                    style: const TextStyle(color: mint, fontSize: 17),
                  ),
                  const SizedBox(height: 22),
                  if (next != null)
                    Text(
                      "Next stay · Space ${next['space']}\n${when(next)} · ${next['reference']}",
                      style: const TextStyle(color: Colors.white),
                    ),
                  const SizedBox(height: 8),
                  if (pending != null) ...[
                    Text(
                      "Unverified booking for Space ${pending['space']} at ${when(pending)}. Check the server and retry this booking if missing.",
                      style: const TextStyle(color: Colors.white),
                    ),
                    FilledButton(
                      onPressed: _checking ? null : _check,
                      child: Text(
                        _checking ? 'Checking reservation…' : 'Check and retry',
                      ),
                    ),
                  ] else
                    FilledButton(
                      key: const Key('reserve'),
                      style: FilledButton.styleFrom(
                        backgroundColor: mint,
                        foregroundColor: ink,
                      ),
                      onPressed: paused
                          ? null
                          : () => _open(ReservePage(client: client)),
                      child: Text(
                        paused ? 'Bookings paused' : 'Reserve a space',
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          key: const Key('history'),
          onPressed: () => _open(HistoryPage(client: client)),
          icon: const Icon(Icons.confirmation_number_outlined),
          label: const Text('My bookings'),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/traffic'),
          icon: const Icon(Icons.traffic_outlined),
          label: const Text('Sample traffic guide'),
        ),
        TextButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            try {
              await client.signOut();
            } on ApiError catch (e) {
              if (messenger.mounted) {
                messenger.showSnackBar(SnackBar(content: Text(e.message)));
              }
            }
          },
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}
