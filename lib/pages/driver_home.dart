import 'package:flutter/material.dart';

import '../client.dart';
import '../util/colors.dart';
import '../util/demo_lot.dart';
import 'park_page.dart';
import 'reserve.dart';

class DriverHome extends StatefulWidget {
  const DriverHome({super.key, required this.client});

  final ParkClient client;

  @override
  State<DriverHome> createState() => _DriverHomeState();
}

class _DriverHomeState extends State<DriverHome> {
  late Future<Json> _lot = widget.client.lot();

  void _reload() => setState(() => _lot = widget.client.lot());

  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    return ParkPage(
      children: [
        PageHeading('Hello, ${client.username}'),
        const SizedBox(height: 20),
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
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final lot = snapshot.requireData;
            String hour(int h) => '${h.toString().padLeft(2, '0')}:00';
            final paused = lot['paused'] == true;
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
                  FilledButton(
                    key: const Key('reserve'),
                    style: FilledButton.styleFrom(
                      backgroundColor: mint,
                      foregroundColor: ink,
                    ),
                    onPressed: paused
                        ? null
                        : () => _open(ReservePage(client: client)),
                    child: Text(paused ? 'Bookings paused' : 'Reserve a space'),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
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
              if (messenger.mounted)
                messenger.showSnackBar(SnackBar(content: Text(e.message)));
            }
          },
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}
