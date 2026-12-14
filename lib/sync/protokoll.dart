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
  AbgleichBericht({this.hin = 'zum PC', this.her = 'vom PC'});

  /// Richtungsangaben für den Text, z. B. „zum PC“ / „vom PC“.
  final String hin;
  final String her;

  int projekte = 0;
  int zeilenEmpfangen = 0;
  int zeilenGesendet = 0;

  /// Ordner-Abgleich: Projekte, deren Stand neu abgelegt wurde.
  int projekteGeschrieben = 0;
  int dateienEmpfangen = 0;
  int dateienGesendet = 0;
  bool schlagworteEmpfangen = false;
  bool schlagworteGesendet = false;

  bool get nichtsGeaendert =>
      zeilenEmpfangen == 0 &&
      zeilenGesendet == 0 &&
      projekteGeschrieben == 0 &&
      dateienEmpfangen == 0 &&
      dateienGesendet == 0 &&
      !schlagworteEmpfangen &&
      !schlagworteGesendet;

  String get text {
    if (nichtsGeaendert) return 'Alles war schon aktuell ($projekte Projekte geprüft).';
    final teile = <String>[];
    if (dateienGesendet > 0) teile.add('$dateienGesendet Dateien $hin');
    if (dateienEmpfangen > 0) teile.add('$dateienEmpfangen Dateien $her');
    if (zeilenGesendet > 0) teile.add('$zeilenGesendet Änderungen $hin');
    if (projekteGeschrieben > 0) teile.add('Stand von $projekteGeschrieben Projekt(en) $hin');
    if (zeilenEmpfangen > 0) teile.add('$zeilenEmpfangen Änderungen $her');
    if (schlagworteGesendet) teile.add('Schlagwortlisten $hin');
    if (schlagworteEmpfangen) teile.add('Schlagwortlisten $her');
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
