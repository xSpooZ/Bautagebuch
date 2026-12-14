import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/ablage.dart';
import '../data/projekt_store.dart';
import 'protokoll.dart';

/// Abgleich mehrerer PCs über einen gemeinsamen Ordner (z. B. in Google Drive).
///
/// Jeder PC arbeitet mit seiner eigenen, lokalen Ablage. Im Abgleichordner
/// liegt pro Projekt und Gerät eine Datei mit allen Zeilen, die nur dieses
/// Gerät schreibt. Dateien (Pläne, Fotos) haben eindeutige Namen und werden
/// nie verändert. Dadurch schreiben nie zwei PCs in dieselbe Datei, und Drive
/// kann keine Konflikte erzeugen. Übernommen wird pro Zeile die neueste
/// Änderung, genau wie beim WLAN-Abgleich.
///
/// ```
/// <Abgleichordner>/Bautagebuch-Abgleich/
///   schlagworte.json
///   projekte/<id>/zeilen-<geraet>.json
///   projekte/<id>/grundrisse|fotos|vorschau/<datei>
/// ```
class OrdnerAbgleich {
  OrdnerAbgleich(this.ablage, String abgleichOrdner) : wurzel = p.join(abgleichOrdner, unterordner);

  static const unterordner = 'Bautagebuch-Abgleich';

  final Ablage ablage;
  final String wurzel;

  String get _projekte => p.join(wurzel, 'projekte');

  Future<AbgleichBericht> abgleichen({void Function(String)? fortschritt}) async {
    final bericht = AbgleichBericht(hin: 'in den Abgleichordner', her: 'aus dem Abgleichordner');
    void melde(String t) => fortschritt?.call(t);
    await Directory(_projekte).create(recursive: true);

    melde('Schlagwortlisten …');
    await _schlagworte(bericht);

    final fremdeIds = <String>[
      await for (final e in Directory(_projekte).list())
        if (e is Directory && projektIdMuster.hasMatch(p.basename(e.path))) p.basename(e.path),
    ];
    final ids = {...await ablage.alleProjektIds(), ...fremdeIds}.where(projektIdMuster.hasMatch).toList();
    bericht.projekte = ids.length;

    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      final lokalDa = await File(p.join(ablage.projektOrdner(id), ProjektStore.dbName)).exists();
      final fremd = await _fremdeZeilen(id);
      // Projekt nur von anderen bekannt, aber noch keine lesbaren Daten (Drive lädt noch): später.
      if (!lokalDa && fremd.isEmpty) continue;
      final store = await ProjektStore.fuerAbgleich(ablage.projektOrdner(id), ablage.geraetId);
      try {
        for (final zeilen in fremd) {
          bericht.zeilenEmpfangen += await store.zeilenUebernehmen(zeilen);
        }
        final name = (await store.info()).name;
        melde('Projekt ${i + 1} von ${ids.length}: $name');
        if (await _eigeneZeilenSchreiben(id, store)) bericht.projekteGeschrieben++;
        await _dateien(id, store, bericht, (t) => melde('Projekt ${i + 1} von ${ids.length}: $t'));
      } finally {
        await store.schliessen();
      }
    }
    if (!bericht.nichtsGeaendert) ablage.aenderungen.value++;
    return bericht;
  }

  Future<void> _schlagworte(AbgleichBericht bericht) async {
    final datei = File(p.join(wurzel, 'schlagworte.json'));
    Map<String, dynamic>? fremd;
    try {
      if (await datei.exists()) fremd = jsonDecode(await datei.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      fremd = null; // Drive schreibt gerade: nächstes Mal.
    }
    if (fremd != null && await ablage.schlagworte.uebernehmen(fremd)) {
      bericht.schlagworteEmpfangen = true;
    } else if (fremd == null || ablage.schlagworte.geaendertAm.compareTo((fremd['geaendertAm'] as String?) ?? '') > 0) {
      await _schreiben(datei, jsonEncode(ablage.schlagworte.alsJson()));
      bericht.schlagworteGesendet = true;
    }
  }

  String _zeilenDatei(String id, String geraet) => p.join(_projekte, id, 'zeilen-$geraet.json');

  Future<List<Map<String, List<Map<String, Object?>>>>> _fremdeZeilen(String id) async {
    final dir = Directory(p.join(_projekte, id));
    if (!await dir.exists()) return const [];
    final eigene = p.basename(_zeilenDatei(id, ablage.geraetId));
    final ergebnis = <Map<String, List<Map<String, Object?>>>>[];
    await for (final e in dir.list()) {
      final name = p.basename(e.path);
      if (e is! File || name == eigene || !name.startsWith('zeilen-') || !name.endsWith('.json')) continue;
      try {
        ergebnis.add(zeilenAusJson(jsonDecode(await e.readAsString())));
      } catch (_) {
        // Unvollständig (Drive lädt noch): beim nächsten Abgleich.
      }
    }
    return ergebnis;
  }

  /// Schreibt die eigenen Zeilen, falls sie sich geändert haben. Gibt true zurück, wenn geschrieben wurde.
  Future<bool> _eigeneZeilenSchreiben(String id, ProjektStore store) async {
    final datei = File(_zeilenDatei(id, ablage.geraetId));
    final text = zeilenAlsJson(await store.alleZeilen());
    try {
      if (await datei.exists() && await datei.readAsString() == text) return false;
    } catch (_) {}
    await _schreiben(datei, text);
    return true;
  }

  Future<void> _dateien(String id, ProjektStore store, AbgleichBericht bericht, void Function(String) melde) async {
    final benoetigt = await store.benoetigteDateien();
    final hier = await store.vorhandeneDateien();
    final holen = <(String, String)>[];
    final schicken = <(String, String)>[];
    for (final ordner in ProjektStore.abgleichOrdner) {
      final dort = await _dateinamen(p.join(_projekte, id, ordner));
      for (final name in benoetigt[ordner] ?? const <String>{}) {
        if (store.dateiPfad(ordner, name) == null) continue;
        final habeIch = hier[ordner]?.contains(name) ?? false;
        final hatOrdner = dort.contains(name);
        if (!habeIch && hatOrdner) holen.add((ordner, name));
        if (habeIch && !hatOrdner) schicken.add((ordner, name));
      }
    }
    final gesamt = holen.length + schicken.length;
    var n = 0;
    for (final (ordner, name) in holen) {
      melde('Datei ${++n} von $gesamt holen');
      await _kopieren(File(p.join(_projekte, id, ordner, name)), File(store.dateiPfad(ordner, name)!));
      bericht.dateienEmpfangen++;
    }
    for (final (ordner, name) in schicken) {
      melde('Datei ${++n} von $gesamt ablegen');
      await _kopieren(File(store.dateiPfad(ordner, name)!), File(p.join(_projekte, id, ordner, name)));
      bericht.dateienGesendet++;
    }
  }

  static Future<Set<String>> _dateinamen(String ordner) async {
    final dir = Directory(ordner);
    if (!await dir.exists()) return {};
    return {
      await for (final e in dir.list())
        if (e is File && !e.path.endsWith('.teil')) p.basename(e.path),
    };
  }

  /// Kopiert über eine .teil-Datei, damit nie eine halbe Datei unter dem richtigen Namen liegt.
  static Future<void> _kopieren(File von, File nach) async {
    await nach.parent.create(recursive: true);
    final teil = File('${nach.path}.teil');
    await von.copy(teil.path);
    if (await nach.exists()) await nach.delete();
    await teil.rename(nach.path);
  }

  static Future<void> _schreiben(File datei, String text) async {
    await datei.parent.create(recursive: true);
    final teil = File('${datei.path}.teil');
    await teil.writeAsString(text, flush: true);
    if (await datei.exists()) await datei.delete();
    await teil.rename(datei.path);
  }
}
