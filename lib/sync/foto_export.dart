import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/ablage.dart';
import '../data/models.dart';
import '../data/projekt_store.dart';

/// Legt eine lesbare Kopie aller Fotos in einem frei gewählten Ordner ab:
///
/// ```
/// <Zielordner>/Bautagebuch-Fotos/<Projekt>/<Plan>/Pin 012 – Elektro – Wand – 2026-12-14 (1).jpg
/// ```
///
/// Der Export ist ein Spiegel: Geänderte Namen werden umbenannt, gelöschte
/// Fotos verschwinden auch dort. Welche Datei zu welchem Foto gehört, merkt
/// sich der Export in `.bautagebuch-export.json`. Nur Dateien aus dieser Liste
/// werden je gelöscht.
class FotoExport {
  FotoExport(this.ablage, String zielOrdner) : wurzel = p.join(zielOrdner, unterordner);

  static const unterordner = 'Bautagebuch-Fotos';

  final Ablage ablage;
  final String wurzel;

  File get _liste => File(p.join(wurzel, '.bautagebuch-export.json'));

  /// Gibt die Anzahl neu kopierter oder umbenannter Dateien zurück.
  Future<int> exportieren({void Function(String)? fortschritt}) async {
    await Directory(wurzel).create(recursive: true);
    final alt = await _alteListe();
    final soll = <String, (String quelle, String ziel)>{};

    final projekte = await ablage.projekte();
    projekte.sort((a, b) => a.angelegtAm.compareTo(b.angelegtAm));
    final projektNamen = <String>{};
    final belegt = <String>{};
    for (final projekt in projekte) {
      fortschritt?.call('Fotos von „${projekt.name}“ …');
      final projektOrdner = _eindeutig(dateiname(projekt.name, ersatz: 'Projekt'), projektNamen);
      final store = await ablage.oeffnen(projekt);
      try {
        final planNamen = <String>{};
        for (final plan in [...await store.geschosse(), ProjektStore.ohnePlan]) {
          final planOrdner = p.join(projektOrdner, _eindeutig(dateiname(plan.name, ersatz: 'Plan'), planNamen));
          if (plan.planDatei != null) {
            soll['plan:${plan.id}'] = (
              store.planPfad(plan),
              p.join(planOrdner, '_Plan${p.extension(plan.planDatei!)}'),
            );
          }
          for (final pin in await store.pins(plan.id)) {
            final fotos = await store.fotos(pin.id);
            for (var i = 0; i < fotos.length; i++) {
              final f = fotos[i];
              final name = fotoName(pin, f, fotos.length > 1 ? i + 1 : null);
              soll['foto:${f.id}'] = (store.fotoPfad(f), _freierPfad(p.join(planOrdner, name), belegt));
            }
          }
        }
      } finally {
        await store.schliessen();
      }
    }

    var kopiert = 0;
    final neueListe = <String, String>{};
    // Zuerst Weggefallenes und Umbenanntes entfernen, damit Namen frei werden.
    for (final MapEntry(key: schluessel, value: rel) in alt.entries) {
      if (soll[schluessel]?.$2 == rel) continue;
      final datei = File(p.join(wurzel, rel));
      if (await datei.exists()) await datei.delete();
    }
    for (final MapEntry(key: schluessel, value: (quelle, rel)) in soll.entries) {
      final ziel = File(p.join(wurzel, rel));
      final q = File(quelle);
      if (!await q.exists()) continue; // Noch nicht abgeglichen.
      if (alt[schluessel] != rel || !await ziel.exists() || await ziel.length() != await q.length()) {
        await ziel.parent.create(recursive: true);
        await q.copy(ziel.path);
        kopiert++;
      }
      neueListe[schluessel] = rel;
    }
    await _liste.writeAsString(jsonEncode(neueListe));
    await _leereOrdnerEntfernen(Directory(wurzel));
    return kopiert;
  }

  Future<Map<String, String>> _alteListe() async {
    try {
      if (!await _liste.exists()) return {};
      return (jsonDecode(await _liste.readAsString()) as Map<String, dynamic>).cast<String, String>();
    } catch (_) {
      return {};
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

  /// „Pin 012 – Elektro – Wand – 2026-12-14 (2).jpg“
  static String fotoName(Pin pin, Foto foto, int? nummer) {
    final d = foto.aufgenommenAm.toLocal();
    final datum = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final teile = [
      'Pin ${pin.nummer.toString().padLeft(3, '0')}',
      for (final s in [pin.gewerk, pin.bauteil, pin.anlage])
        if (s != null && s.trim().isNotEmpty) s.trim(),
      datum,
    ];
    final endung = p.extension(foto.datei).isEmpty ? '.jpg' : p.extension(foto.datei).toLowerCase();
    return dateiname('${teile.join(' – ')}${nummer == null ? '' : ' ($nummer)'}', ersatz: 'Foto') + endung;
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
