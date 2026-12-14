/// Datenmodelle der App.
library;

import 'schlagworte.dart';

export 'schlagworte.dart' show Kategorie;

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

/// Ein Punkt auf dem Grundriss, an dem fotografiert wurde.
class Pin {
  Pin({
    required this.id,
    required this.geschossId,
    required this.nummer,
    required this.x,
    required this.y,
    this.richtung,
    this.notiz = '',
    required this.erstelltAm,
    this.gewerk,
    this.bauteil,
    this.anlage,
    this.zustand,
  });

  final String id;
  final String geschossId;

  /// Laufende Nummer im Projekt (für Bericht und Anzeige).
  final int nummer;

  /// Position relativ zum Grundriss: 0 = links/oben, 1 = rechts/unten.
  final double x;
  final double y;

  /// Blickrichtung in Grad, im Uhrzeigersinn, 0 = nach oben auf dem Plan. null = keine Richtung.
  final double? richtung;
  final String notiz;
  final DateTime erstelltAm;

  // Schlagworte (Etappe 3), jeweils höchstens ein Wert.
  final String? gewerk;
  final String? bauteil;
  final String? anlage;
  final String? zustand;

  String? schlagwort(Kategorie k) => switch (k) {
    Kategorie.gewerk => gewerk,
    Kategorie.bauteil => bauteil,
    Kategorie.anlage => anlage,
    Kategorie.zustand => zustand,
  };

  factory Pin.ausZeile(Map<String, Object?> z) => Pin(
    id: z['id'] as String,
    geschossId: z['geschoss_id'] as String,
    nummer: z['nummer'] as int,
    x: (z['x'] as num).toDouble(),
    y: (z['y'] as num).toDouble(),
    richtung: (z['richtung'] as num?)?.toDouble(),
    notiz: (z['notiz'] as String?) ?? '',
    erstelltAm: DateTime.parse(z['erstellt_am'] as String).toLocal(),
    gewerk: z['gewerk'] as String?,
    bauteil: z['bauteil'] as String?,
    anlage: z['anlage'] as String?,
    zustand: z['zustand'] as String?,
  );
}

/// Zusatzinfos eines Pins für Anzeige und Filter.
class PinInfo {
  PinInfo({required this.fotoAnzahl, this.erstesFoto});

  final int fotoAnzahl;

  /// Aufnahmezeitpunkt des ältesten Fotos.
  final DateTime? erstesFoto;
}

class Foto {
  Foto({
    required this.id,
    required this.pinId,
    required this.datei,
    required this.aufgenommenAm,
    required this.sortierung,
  });

  final String id;
  final String pinId;

  /// Dateiname im Unterordner `fotos/`. Die Vorschau liegt unter `vorschau/<id>.jpg`.
  final String datei;
  final DateTime aufgenommenAm;
  final int sortierung;

  factory Foto.ausZeile(Map<String, Object?> z) => Foto(
    id: z['id'] as String,
    pinId: z['pin_id'] as String,
    datei: z['datei'] as String,
    aufgenommenAm: DateTime.parse(z['aufgenommen_am'] as String).toLocal(),
    sortierung: z['sortierung'] as int,
  );
}
