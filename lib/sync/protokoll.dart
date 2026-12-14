import 'dart:convert';

/// Gemeinsame Hilfen für Server und Client des WLAN-Abgleichs.
final projektIdMuster = RegExp(r'^[0-9a-fA-F-]{8,64}$');

/// SQLite-Zeilen sind JSON-fähig (String, int, double, null). Nur Typ-Anpassung.
Map<String, List<Map<String, Object?>>> zeilenAusJson(Object? json) {
  final m = json as Map<String, dynamic>;
  return {
    for (final e in m.entries) e.key: [for (final z in e.value as List) Map<String, Object?>.from(z as Map)],
  };
}

String zeilenAlsJson(Map<String, List<Map<String, Object?>>> zeilen) => jsonEncode(zeilen);

/// Ergebnis eines Abgleichs.
class AbgleichBericht {
  int projekte = 0;
  int zeilenEmpfangen = 0;
  int zeilenGesendet = 0;
  int dateienEmpfangen = 0;
  int dateienGesendet = 0;
  bool schlagworteEmpfangen = false;
  bool schlagworteGesendet = false;

  bool get nichtsGeaendert =>
      zeilenEmpfangen == 0 &&
      zeilenGesendet == 0 &&
      dateienEmpfangen == 0 &&
      dateienGesendet == 0 &&
      !schlagworteEmpfangen &&
      !schlagworteGesendet;

  String get text {
    if (nichtsGeaendert) return 'Alles war schon aktuell ($projekte Projekte geprüft).';
    final teile = <String>[];
    if (dateienGesendet > 0) teile.add('$dateienGesendet Dateien zum PC');
    if (dateienEmpfangen > 0) teile.add('$dateienEmpfangen Dateien vom PC');
    if (zeilenGesendet > 0) teile.add('$zeilenGesendet Änderungen zum PC');
    if (zeilenEmpfangen > 0) teile.add('$zeilenEmpfangen Änderungen vom PC');
    if (schlagworteGesendet) teile.add('Schlagwortlisten zum PC');
    if (schlagworteEmpfangen) teile.add('Schlagwortlisten vom PC');
    return '${teile.join(', ')}.';
  }

  Map<String, Object?> alsJson() => {
    'projekte': projekte,
    'zeilenEmpfangen': zeilenEmpfangen,
    'zeilenGesendet': zeilenGesendet,
    'dateienEmpfangen': dateienEmpfangen,
    'dateienGesendet': dateienGesendet,
  };
}
