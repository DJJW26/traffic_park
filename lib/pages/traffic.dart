import 'package:flutter/material.dart';

import '../util/traffic_data.dart';
import 'park_page.dart';

class TrafficPage extends StatelessWidget {
  const TrafficPage({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ParkPage(
      children: [
        const PageHeading('Traffic guide'),
        const SizedBox(height: 12),
        Text('Sample schedule', style: text.titleMedium),
        const Text('This offline example does not show live conditions.'),
        const SizedBox(height: 20),
        for (final entry in sampleTraffic) ...[
          const Divider(height: 24),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(entry.time, style: text.bodyLarge),
              Text(entry.condition, style: text.titleMedium),
            ],
          ),
        ],
      ],
    );
  }
}
