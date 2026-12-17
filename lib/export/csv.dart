import 'dart:convert';
import 'dart:typed_data';

/// CSV für deutsches Excel: Semikolon, UTF-8 mit BOM, Zeilenende CRLF.
Uint8List csvSchreiben(List<String> kopf, List<List<Object?>> zeilen) {
  final b = StringBuffer('\uFEFF');
  for (final z in [kopf, ...zeilen]) {
    b
      ..write(z.map(_feld).join(';'))
      ..write('\r\n');
  }
  return Uint8List.fromList(utf8.encode(b.toString()));
}

String _feld(Object? wert) {
  final s = switch (wert) {
    null => '',
    DateTime d => datumZeitText(d),
    double d => d.toString().replaceAll('.', ','),
    _ => wert.toString(),
  };
  if (s.contains(RegExp(r'[;"\r\n]')) || s.startsWith(' ') || s.endsWith(' ')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String _zwei(int n) => n.toString().padLeft(2, '0');

String datumText(DateTime d) => '${_zwei(d.day)}.${_zwei(d.month)}.${d.year}';

String datumZeitText(DateTime d) {
  final l = d.toLocal();
  return '${datumText(l)} ${_zwei(l.hour)}:${_zwei(l.minute)}';
}
