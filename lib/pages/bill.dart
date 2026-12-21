import 'package:flutter/material.dart';

import '../util/colors.dart';
import '../util/demo_lot.dart';
import 'park_page.dart';

class BillPage extends StatefulWidget {
  const BillPage({super.key, required this.space});

  final int space;

  @override
  State<BillPage> createState() => _BillPageState();
}

class _BillPageState extends State<BillPage> {
  int _hours = 1;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ParkPage(
      children: [
        const PageHeading('Parking estimate'),
        const SizedBox(height: 20),
        Text('Space ${widget.space}', style: text.titleLarge),
        const SizedBox(height: 4),
        Text('Demo rate · ${formatUsd(hourlyRateCents)} per hour'),
        const Divider(height: 40),
        Text('Duration', style: text.titleMedium),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton.outlined(
              key: const Key('remove-hour'),
              tooltip: 'Remove an hour',
              onPressed: _hours > 1 ? () => setState(() => _hours--) : null,
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: Text(
                _hours == 1 ? '1 hour' : '$_hours hours',
                style: text.titleMedium,
                textAlign: TextAlign.center,
              ),
            ),
            IconButton.outlined(
              key: const Key('add-hour'),
              tooltip: 'Add an hour',
              onPressed: _hours < maxHours
                  ? () => setState(() => _hours++)
                  : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const Divider(height: 40),
        Text('Estimated total', style: text.titleMedium),
        Semantics(
          liveRegion: true,
          child: Text(
            formatUsd(hourlyRateCents * _hours),
            key: const Key('total'),
            style: text.displaySmall?.copyWith(color: pine),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Estimate only. No space has been reserved.'),
      ],
    );
  }
}
