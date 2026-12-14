String _zwei(int n) => n.toString().padLeft(2, '0');

String datum(DateTime d) => '${_zwei(d.day)}.${_zwei(d.month)}.${d.year}';

String datumZeit(DateTime d) => '${datum(d)} ${_zwei(d.hour)}:${_zwei(d.minute)}';

/// Blickrichtung als Text, z. B. „45° (oben rechts)“.
String richtungText(double? grad) {
  if (grad == null) return 'keine';
  const namen = ['oben', 'oben rechts', 'rechts', 'unten rechts', 'unten', 'unten links', 'links', 'oben links'];
  final i = ((grad % 360) / 45).round() % 8;
  return '${grad.round()}° (${namen[i]})';
}
