import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/ablage.dart';
import '../data/projekt_store.dart';
import 'kopplung.dart';
import 'protokoll.dart';

class AbgleichFehler implements Exception {
  AbgleichFehler(this.meldung);
  final String meldung;
  @override
  String toString() => meldung;
}

/// Führt auf dem Handy den Abgleich mit dem PC durch.
class AbgleichClient {
  AbgleichClient(this.ablage, this.partner);

  final Ablage ablage;
  final Partner partner;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  late String _basis;

  void schliessen() => _http.close(force: true);

  Future<HttpClientResponse> _senden(String methode, String pfad, {Object? json, File? datei}) async {
    final req = await _http.openUrl(methode, Uri.parse('$_basis$pfad'));
    req.headers.set(schluesselHeader, partner.code);
    if (json != null) {
      final bytes = utf8.encode(jsonEncode(json));
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
    } else if (datei != null) {
      req.contentLength = await datei.length();
      await req.addStream(datei.openRead());
    }
    final res = await req.close();
    if (res.statusCode == HttpStatus.unauthorized) {
      await res.drain<void>();
      throw AbgleichFehler('Der PC kennt diesen Kopplungscode nicht. Bitte neu koppeln.');
    }
    if (res.statusCode != HttpStatus.ok) {
      final text = await utf8.decoder.bind(res).join();
      throw AbgleichFehler('PC antwortet mit Fehler ${res.statusCode}: $text');
    }
    return res;
  }

  Future<Object?> _json(String methode, String pfad, {Object? json}) async {
    final res = await _senden(methode, pfad, json: json);
    return jsonDecode(await utf8.decoder.bind(res).join());
  }

  /// Sucht die erreichbare Adresse des PCs.
  Future<void> _verbinden() async {
    for (final a in partner.adressen) {
      _basis = 'http://$a:${partner.port}/';
      try {
        final s = await _json('GET', 'status').timeout(const Duration(seconds: 5)) as Map<String, dynamic>;
        if (s['app'] == 'bautagebuch') return;
      } on AbgleichFehler {
        rethrow;
      } catch (_) {}
    }
    throw AbgleichFehler('PC nicht erreichbar. Läuft Bautagebuch auf dem PC, und sind Handy und PC im selben WLAN?');
  }

  Future<AbgleichBericht> abgleichen({void Function(String)? fortschritt}) async {
    final bericht = AbgleichBericht();
    void melde(String t) => fortschritt?.call(t);

    melde('Verbinde mit dem PC …');
    await _verbinden();

    melde('Schlagwortlisten …');
    final fremdeListen = await _json('GET', 'schlagworte') as Map<String, dynamic>;
    if (await ablage.schlagworte.uebernehmen(fremdeListen)) {
      bericht.schlagworteEmpfangen = true;
    } else if (ablage.schlagworte.geaendertAm.compareTo((fremdeListen['geaendertAm'] as String?) ?? '') > 0) {
      await _json('PUT', 'schlagworte', json: ablage.schlagworte.alsJson());
      bericht.schlagworteGesendet = true;
    }

    final fremdeIds = ((await _json('GET', 'projekte')) as List).cast<String>();
    final ids = {...await ablage.alleProjektIds(), ...fremdeIds}.where(projektIdMuster.hasMatch).toList();
    bericht.projekte = ids.length;

    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      final store = await ProjektStore.fuerAbgleich(ablage.projektOrdner(id), ablage.geraetId);
      try {
        final name = (await store.info()).name;
        melde('Projekt ${i + 1} von ${ids.length}: $name');
        await _projekt(id, store, bericht, (t) => melde('Projekt ${i + 1} von ${ids.length}: $t'));
      } finally {
        await store.schliessen();
      }
    }

    melde('Abschließen …');
    await _json('POST', 'fertig', json: bericht.alsJson());
    ablage.aenderungen.value++;
    return bericht;
  }

  Future<void> _projekt(String id, ProjektStore store, AbgleichBericht bericht, void Function(String) melde) async {
    final pfad = 'projekt/$id';

    // 1. Zeilen vom PC übernehmen, soweit neuer.
    final fremd = zeilenAusJson(await _json('GET', '$pfad/zeilen'));
    bericht.zeilenEmpfangen += await store.zeilenUebernehmen(fremd);

    // 2. Eigene Zeilen senden, die beim PC fehlen oder älter sind.
    final eigene = await store.alleZeilen();
    final senden = <String, List<Map<String, Object?>>>{};
    for (final MapEntry(key: tabelle, value: schluessel) in ProjektStore.abgleichTabellen.entries) {
      final dort = {for (final z in fremd[tabelle] ?? const <Map<String, Object?>>[]) z[schluessel]: z};
      final liste = [
        for (final z in eigene[tabelle] ?? const <Map<String, Object?>>[])
          if (dort[z[schluessel]] == null || ProjektStore.istNeuer(z, dort[z[schluessel]]!)) z,
      ];
      if (liste.isNotEmpty) senden[tabelle] = liste;
    }
    if (senden.isNotEmpty) {
      final antwort = await _json('POST', '$pfad/zeilen', json: senden) as Map<String, dynamic>;
      bericht.zeilenGesendet += antwort['uebernommen'] as int;
    }

    // 3. Dateien: fehlende holen, beim PC fehlende senden.
    final benoetigt = await store.benoetigteDateien();
    final hier = await store.vorhandeneDateien();
    final dortJson = await _json('GET', '$pfad/dateien') as Map<String, dynamic>;
    final dort = {
      for (final e in dortJson.entries) e.key: {...(e.value as List).cast<String>()},
    };

    final holen = <(String, String)>[];
    final schicken = <(String, String)>[];
    for (final ordner in ProjektStore.abgleichOrdner) {
      for (final name in benoetigt[ordner] ?? const <String>{}) {
        final habeIch = hier[ordner]?.contains(name) ?? false;
        final hatPc = dort[ordner]?.contains(name) ?? false;
        if (!habeIch && hatPc) holen.add((ordner, name));
        if (habeIch && !hatPc) schicken.add((ordner, name));
      }
    }

    final gesamt = holen.length + schicken.length;
    var n = 0;
    for (final (ordner, name) in holen) {
      melde('Datei ${++n} von $gesamt vom PC');
      final ziel = store.dateiPfad(ordner, name)!;
      final res = await _senden('GET', '$pfad/datei/$ordner/${Uri.encodeComponent(name)}');
      final teil = File('$ziel.teil');
      await Directory(p.dirname(ziel)).create(recursive: true);
      final sink = teil.openWrite();
      await sink.addStream(res);
      await sink.close();
      await teil.rename(ziel);
      bericht.dateienEmpfangen++;
    }
    for (final (ordner, name) in schicken) {
      melde('Datei ${++n} von $gesamt zum PC');
      final res = await _senden(
        'PUT',
        '$pfad/datei/$ordner/${Uri.encodeComponent(name)}',
        datei: File(store.dateiPfad(ordner, name)!),
      );
      await res.drain<void>();
      bericht.dateienGesendet++;
    }
  }
}
