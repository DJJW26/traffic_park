import 'package:flutter/material.dart';

import '../util/demo_lot.dart';
import 'park_page.dart';

class BookPage extends StatelessWidget {
  const BookPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return ParkPage(
      children: [
        const PageHeading('Choose a space'),
        const SizedBox(height: 8),
        const Text('Select a demo space to estimate the cost.'),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final width = constraints.maxWidth;
            final columns = ((width + gap) / (96 * scale + gap)).floor().clamp(
              1,
              4,
            );
            final cellWidth = (width - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var space = 1; space <= spaceCount; space++)
                  SizedBox(
                    width: cellWidth,
                    child: _SpaceButton(space),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _SpaceButton extends StatelessWidget {
  const _SpaceButton(this.space);

  final int space;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonal(
      key: Key('space-$space'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 64),
        padding: const EdgeInsets.all(8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: () => Navigator.pushNamed(context, '/bill', arguments: space),
      child: Text('Space $space'),
    );
  }
}
