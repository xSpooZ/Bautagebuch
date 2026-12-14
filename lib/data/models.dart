/// Datenmodelle der App.
library;

class ProjektInfo {
  ProjektInfo({
    required this.id,
    required this.name,
    required this.adresse,
    required this.angelegtAm,
    required this.ordner,
  });

  final String id;
  final String name;
  final String adresse;
  final DateTime angelegtAm;

  /// Absoluter Pfad des Projektordners.
  final String ordner;
}

class Geschoss {
  Geschoss({
    required this.id,
    required this.name,
    required this.sortierung,
    this.planDatei,
    this.planBreite,
    this.planHoehe,
  });

  final String id;
  final String name;
  final int sortierung;

  /// Dateiname im Unterordner `grundrisse/`, oder null, wenn noch kein Plan importiert ist.
  final String? planDatei;
  final int? planBreite;
  final int? planHoehe;

  bool get hatPlan => planDatei != null;

  factory Geschoss.ausZeile(Map<String, Object?> z) => Geschoss(
        id: z['id'] as String,
        name: z['name'] as String,
        sortierung: z['sortierung'] as int,
        planDatei: z['plan_datei'] as String?,
        planBreite: z['plan_breite'] as int?,
        planHoehe: z['plan_hoehe'] as int?,
      );
}
