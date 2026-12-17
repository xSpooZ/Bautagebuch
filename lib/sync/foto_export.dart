import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../data/ablage.dart';
import '../data/models.dart';
import '../data/projekt_store.dart';
import '../export/csv.dart';
import '../export/plan_mit_pins.dart';

/// Legt eine lesbare Kopie aller Fotos in einem frei gewählten Ordner ab:
///
/// ```
/// <Zielordner>/Bautagebuch-Fotos/<Projekt>/
///   Pins.csv                     alle Pins mit Schlagworten und Notiz
///   Mängel.csv                   alle Mängel/Aufgaben
///   <Plan>/
///     _Plan mit Pins.jpg         Plan mit eingezeichneten, nummerierten Pins
///     Pin 012 – Elektro – Wand/  ein Ordner je Pin
///       Pin 012 – 2026-12-14 (1).jpg
/// ```
///
/// Der Export ist ein Spiegel: Geänderte Namen werden umbenannt, gelöschte
/// Fotos verschwinden auch dort. Welche Datei wozu gehört, merkt sich der
/// Export in `.bautagebuch-export.json`. Nur Dateien aus dieser Liste werden
/// je gelöscht.
class FotoExport {
  FotoExport(this.ablage, String zielOrdner) : wurzel = p.join(zielOrdner, unterordner);

  static const unterordner = 'Bautagebuch-Fotos';
  static const planDateiname = '_Plan mit Pins.jpg';

  /// Pinfarbe ohne Zustand (wie im PDF-Bericht).
  static const standardFarbe = 0xFF2E6B4F;

  final Ablage ablage;
  final String wurzel;

  File get _liste => File(p.join(wurzel, '.bautagebuch-export.json'));

  /// Gibt die Anzahl neu geschriebener oder umbenannter Dateien zurück.
  Future<int> exportieren({void Function(String)? fortschritt}) async {
    await Directory(wurzel).create(recursive: true);
    final (alt, altSignaturen) = await _alteListe();
    final soll = <String, _Ziel>{};

    final projekte = await ablage.projekte();
    projekte.sort((a, b) => a.angelegtAm.compareTo(b.angelegtAm));
    final projektNamen = <String>{};
    for (final projekt in projekte) {
      fortschritt?.call('Fotos von „${projekt.name}“ …');
      final projektOrdner = _eindeutig(dateiname(projekt.name, ersatz: 'Projekt'), projektNamen);
      final store = await ablage.oeffnen(projekt);
      final pinZeilen = <List<Object?>>[];
      final mangelZeilen = <List<Object?>>[];
      try {
        final planNamen = {'pins.csv', 'mängel.csv'};
        for (final plan in [...await store.geschosse(), ProjektStore.ohnePlan]) {
          final planOrdner = p.join(projektOrdner, _eindeutig(dateiname(plan.name, ersatz: 'Plan'), planNamen));
          final pins = await store.pins(plan.id);
          final ohne = plan.id == ProjektStore.ohnePlanId;

          if (plan.planDatei != null && !ohne) {
            final quelle = store.planPfad(plan);
            final planPins = [
              for (final pin in pins)
                PlanPin(
                  nummer: pin.nummer,
                  x: pin.x,
                  y: pin.y,
                  richtung: pin.richtung,
                  farbe: ablage.schlagworte.farbe(pin.zustand) ?? standardFarbe,
                ),
            ];
            soll['planbild:${plan.id}'] = _Ziel.erzeugt(
              p.join(planOrdner, planDateiname),
              signatur: [plan.planDatei, ...planPins.map((x) => x.signatur)].join('|'),
              quelle: quelle,
              erzeugen: () async => planMitPinsZeichnen(await File(quelle).readAsBytes(), planPins),
            );
          }

          final pinNamen = {planDateiname.toLowerCase()};
          for (final pin in pins) {
            final pinOrdner = p.join(planOrdner, _eindeutig(pinOrdnerName(pin), pinNamen));
            final fotos = await store.fotos(pin.id);
            final belegt = <String>{};
            for (var i = 0; i < fotos.length; i++) {
              final f = fotos[i];
              final name = fotoName(pin, f, fotos.length > 1 ? i + 1 : null);
              soll['foto:${f.id}'] = _Ziel.kopie(_freierPfad(p.join(pinOrdner, name), belegt), store.fotoPfad(f));
            }
            final maengel = await store.maengel(pin.id);
            pinZeilen.add([
              plan.name,
              pin.nummer,
              p.basename(pinOrdner),
              pin.gewerk,
              pin.bauteil,
              pin.anlage,
              pin.zustand,
              pin.richtung?.round(),
              pin.notiz.trim().isEmpty ? null : pin.notiz.trim(),
              fotos.length,
              pin.erstelltAm,
              maengel.where((m) => !m.erledigt).length,
              maengel.length,
              if (ohne) ...[null, null] else ...[(pin.x * 1000).round() / 10, (pin.y * 1000).round() / 10],
              p.join(p.basename(planOrdner), p.basename(pinOrdner)),
            ]);
            for (final m in maengel) {
              mangelZeilen.add([
                plan.name,
                pin.nummer,
                p.basename(pinOrdner),
                m.titel,
                m.beschreibung.isEmpty ? null : m.beschreibung,
                m.zustaendig.isEmpty ? null : m.zustaendig,
                m.frist == null ? null : datumText(m.frist!),
                m.erledigt ? 'erledigt' : (m.ueberfaellig ? 'überfällig' : 'offen'),
                m.erledigtAm == null ? null : datumText(m.erledigtAm!),
                m.erstelltAm,
              ]);
            }
          }
        }
      } finally {
        await store.schliessen();
      }
      soll['pins:${projekt.id}'] = _Ziel.inhalt(p.join(projektOrdner, 'Pins.csv'), csvSchreiben(pinKopf, pinZeilen));
      soll['maengel:${projekt.id}'] = _Ziel.inhalt(
        p.join(projektOrdner, 'Mängel.csv'),
        csvSchreiben(mangelKopf, mangelZeilen),
      );
    }

    var geschrieben = 0;
    final neueListe = <String, String>{};
    final neueSignaturen = <String, String>{};
    // Zuerst Weggefallenes und Umbenanntes entfernen, damit Namen frei werden.
    for (final MapEntry(key: schluessel, value: rel) in alt.entries) {
      if (soll[schluessel]?.rel == rel) continue;
      final datei = File(p.join(wurzel, rel));
      if (await datei.exists()) await datei.delete();
    }
    for (final MapEntry(key: schluessel, value: z) in soll.entries) {
      final ziel = File(p.join(wurzel, z.rel));
      final quelle = z.quelle == null ? null : File(z.quelle!);
      if (quelle != null && !await quelle.exists()) continue; // Noch nicht abgeglichen.
      final unveraendert = alt[schluessel] == z.rel && await ziel.exists();
      if (z.signatur == null) {
        // Kopie: an der Größe erkennen, ob sich etwas geändert hat.
        if (!unveraendert || await ziel.length() != await quelle!.length()) {
          await ziel.parent.create(recursive: true);
          await quelle!.copy(ziel.path);
          geschrieben++;
        }
      } else {
        if (!unveraendert || altSignaturen[schluessel] != z.signatur) {
          try {
            final bytes = await z.erzeugen!();
            await ziel.parent.create(recursive: true);
            await ziel.writeAsBytes(bytes);
            geschrieben++;
          } on FormatException {
            continue; // Plan nicht lesbar: ohne Planbild weitermachen.
          }
        }
        neueSignaturen[schluessel] = z.signatur!;
      }
      neueListe[schluessel] = z.rel;
    }
    await _liste.writeAsString(jsonEncode({'dateien': neueListe, 'signaturen': neueSignaturen}));
    await _leereOrdnerEntfernen(Directory(wurzel));
    return geschrieben;
  }

  static const pinKopf = [
    'Plan', 'Pin', 'Bezeichnung', 'Gewerk', 'Bauteil', 'Anlage', 'Zustand', 'Blickrichtung (°)', 'Notiz', //
    'Fotos', 'Angelegt', 'Mängel offen', 'Mängel gesamt', 'Position X (%)', 'Position Y (%)', 'Ordner',
  ];

  static const mangelKopf = [
    'Plan', 'Pin', 'Bezeichnung', 'Titel', 'Beschreibung', 'Zuständig', 'Frist', 'Status', 'Erledigt am', //
    'Angelegt',
  ];

  /// Liest die Liste des letzten Exports. Ältere Versionen speicherten nur die Dateien.
  Future<(Map<String, String>, Map<String, String>)> _alteListe() async {
    try {
      if (!await _liste.exists()) return (<String, String>{}, <String, String>{});
      final json = jsonDecode(await _liste.readAsString()) as Map<String, dynamic>;
      if (json['dateien'] is Map) {
        return (
          (json['dateien'] as Map).cast<String, String>(),
          ((json['signaturen'] as Map?) ?? const {}).cast<String, String>(),
        );
      }
      return (json.cast<String, String>(), <String, String>{});
    } catch (_) {
      return (<String, String>{}, <String, String>{});
    }
  }

  static String _freierPfad(String rel, Set<String> belegt) {
    var kandidat = rel;
    for (var n = 2; belegt.contains(kandidat.toLowerCase()); n++) {
      kandidat = '${p.withoutExtension(rel)} [$n]${p.extension(rel)}';
    }
    belegt.add(kandidat.toLowerCase());
    return kandidat;
  }

  static String _eindeutig(String name, Set<String> vergeben) {
    var kandidat = name;
    for (var n = 2; vergeben.contains(kandidat.toLowerCase()); n++) {
      kandidat = '$name ($n)';
    }
    vergeben.add(kandidat.toLowerCase());
    return kandidat;
  }

  static String _pinNummer(Pin pin) => 'Pin ${pin.nummer.toString().padLeft(3, '0')}';

  /// Ordnername eines Pins: „Pin 012 – Elektro – Wand – Lüftung“.
  static String pinOrdnerName(Pin pin) => dateiname(
    [
      _pinNummer(pin),
      for (final s in [pin.gewerk, pin.bauteil, pin.anlage])
        if (s != null && s.trim().isNotEmpty) s.trim(),
    ].join(' – '),
    ersatz: _pinNummer(pin),
  );

  /// „Pin 012 – 2026-12-14 (2).jpg“
  static String fotoName(Pin pin, Foto foto, int? nummer) {
    final d = foto.aufgenommenAm.toLocal();
    final datum = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final endung = p.extension(foto.datei).isEmpty ? '.jpg' : p.extension(foto.datei).toLowerCase();
    return dateiname('${_pinNummer(pin)} – $datum${nummer == null ? '' : ' ($nummer)'}', ersatz: 'Foto') + endung;
  }

  /// Macht aus einem beliebigen Text einen gültigen Windows-Datei- oder Ordnernamen.
  static String dateiname(String text, {required String ersatz}) {
    var s = text.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    s = s.replaceAll(RegExp(r'[. ]+$'), '');
    if (s.length > 80) s = s.substring(0, 80).trim();
    if (s.isEmpty) return ersatz;
    const reserviert = {'CON', 'PRN', 'AUX', 'NUL', 'COM1', 'COM2', 'COM3', 'LPT1', 'LPT2', 'LPT3'};
    if (reserviert.contains(s.toUpperCase())) return '_$s';
    return s;
  }

  static Future<void> _leereOrdnerEntfernen(Directory dir) async {
    await for (final e in dir.list()) {
      if (e is Directory) {
        await _leereOrdnerEntfernen(e);
        if (await e.list().isEmpty) await e.delete();
      }
    }
  }
}

/// Eine Datei im Export: Kopie eines Fotos oder erzeugter Inhalt (Planbild, CSV).
class _Ziel {
  _Ziel.kopie(this.rel, String this.quelle) : signatur = null, erzeugen = null;

  _Ziel.erzeugt(this.rel, {required String this.signatur, this.quelle, required this.erzeugen});

  _Ziel.inhalt(this.rel, Uint8List bytes)
    : quelle = null,
      signatur = _pruefsumme(bytes),
      erzeugen = (() async => bytes);

  final String rel;

  /// Datei, die vorhanden sein muss (sonst wird das Ziel übersprungen).
  final String? quelle;

  /// Bei erzeugten Dateien: ändert sie sich, wird neu geschrieben.
  final String? signatur;
  final Future<Uint8List> Function()? erzeugen;

  /// FNV-1a (32 Bit) als Hex-Text.
  static String _pruefsumme(Uint8List bytes) {
    var h = 0x811c9dc5;
    for (final b in bytes) {
      h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF;
    }
    return '${bytes.length}-${h.toRadixString(16)}';
  }
}
