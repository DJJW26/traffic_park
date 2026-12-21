import 'package:flutter/material.dart';

import '../util/colors.dart';
import '../util/demo_lot.dart';
import 'park_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ParkPage(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: ink,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 320),
                  curve: Curves.easeOut,
                  builder: (context, value, child) => Opacity(
                    opacity: value,
                    child: child,
                  ),
                  child: const Icon(
                    Icons.directions_car_rounded,
                    size: 48,
                    color: mint,
                    semanticLabel: 'Parking',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Demo lot',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$spaceCount spaces · ${formatUsd(hourlyRateCents)} per hour',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: mint, fontSize: 16),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  key: const Key('book'),
                  style: FilledButton.styleFrom(
                    backgroundColor: mint,
                    foregroundColor: ink,
                    minimumSize: const Size(0, 52),
                  ),
                  onPressed: () => Navigator.pushNamed(context, '/book'),
                  child: const Text('Choose a space'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          key: const Key('traffic'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
          onPressed: () => Navigator.pushNamed(context, '/traffic'),
          icon: const Icon(Icons.traffic_outlined),
          label: const Text('Traffic guide'),
        ),
        const SizedBox(height: 20),
        const Text(
          'Explore sample spaces and prices offline. '
          'This demo does not reserve a space.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
