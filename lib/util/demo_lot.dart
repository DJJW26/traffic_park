const spaceCount = 20;
const hourlyRateCents = 100;
const maxHours = 8;

String formatUsd(int cents) {
  final dollars = cents ~/ 100;
  final remainder = (cents % 100).toString().padLeft(2, '0');
  return '\$$dollars.$remainder';
}
