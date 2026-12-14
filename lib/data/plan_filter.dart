import 'models.dart';

/// Filter für die Pins eines Plans. Leere Auswahl in einer Kategorie = kein Filter.
class PlanFilter {
  PlanFilter({Map<Kategorie, Set<String>>? werte, this.von, this.bis})
    : werte = werte ?? {for (final k in Kategorie.values) k: <String>{}};

  /// Platzhalter für „ohne Schlagwort“ in der Auswahl.
  static const ohne = '\u0000ohne';

  final Map<Kategorie, Set<String>> werte;

  /// Zeitraum (jeweils ganzer Tag, einschließlich).
  DateTime? von;
  DateTime? bis;

  bool get aktiv => anzahlAktiv > 0;

  int get anzahlAktiv => werte.values.where((s) => s.isNotEmpty).length + (von != null || bis != null ? 1 : 0);

  void zuruecksetzen() {
    for (final s in werte.values) {
      s.clear();
    }
    von = null;
    bis = null;
  }

  /// Datum, nach dem gefiltert wird: ältestes Foto, sonst Anlagezeitpunkt des Pins.
  static DateTime datumVon(Pin pin, PinInfo? info) => info?.erstesFoto ?? pin.erstelltAm;

  bool passt(Pin pin, PinInfo? info) {
    for (final k in Kategorie.values) {
      final auswahl = werte[k]!;
      if (auswahl.isEmpty) continue;
      final wert = pin.schlagwort(k);
      if (!auswahl.contains(wert ?? ohne)) return false;
    }
    final d = datumVon(pin, info);
    final tag = DateTime(d.year, d.month, d.day);
    if (von != null && tag.isBefore(DateTime(von!.year, von!.month, von!.day))) return false;
    if (bis != null && tag.isAfter(DateTime(bis!.year, bis!.month, bis!.day))) return false;
    return true;
  }
}
