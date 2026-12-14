import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/ablage.dart';
import '../data/projekt_store.dart';
import 'kopplung.dart';
import 'protokoll.dart';

/// Läuft im PC-Programm und beantwortet die Abgleich-Anfragen des Handys.
class AbgleichServer {
  AbgleichServer(this.ablage, this.kopplung, {this.port = abgleichPort, this.nachAbgleich});

  final Ablage ablage;
  final PcKopplung kopplung;
  final int port;

  /// Wird aufgerufen, wenn ein Handy einen Abgleich abgeschlossen hat.
  final void Function(Map<String, Object?> bericht)? nachAbgleich;

  HttpServer? _server;
  Object? fehler;

  bool get laeuft => _server != null;

  /// Tatsächlicher Port (bei [port] 0 vom System vergeben, für Tests).
  int get tatsaechlicherPort => _server?.port ?? port;

  Future<void> starten() async {
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _server!.listen(_anfrage, onError: (_) {});
    } catch (e) {
      fehler = e;
    }
  }

  Future<void> stoppen() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _anfrage(HttpRequest req) async {
    final res = req.response;
    try {
      if (codeNormalisieren(req.headers.value(schluesselHeader) ?? '') != kopplung.code) {
        res.statusCode = HttpStatus.unauthorized;
        res.write('Falscher Kopplungscode');
        return;
      }
      await _verarbeiten(req, res, req.uri.pathSegments);
    } catch (e) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        res.write('$e');
      } catch (_) {}
    } finally {
      await res.close();
    }
  }

  Future<void> _json(HttpResponse res, Object? daten) async {
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(daten));
  }

  Future<Object?> _jsonLesen(HttpRequest req) async => jsonDecode(await utf8.decoder.bind(req).join());

  Future<void> _verarbeiten(HttpRequest req, HttpResponse res, List<String> s) async {
    final m = req.method;
    if (m == 'GET' && s.length == 1 && s[0] == 'status') {
      return _json(res, {'app': 'bautagebuch', 'geraet': ablage.geraetId, 'name': Platform.localHostname});
    }
    if (m == 'GET' && s.length == 1 && s[0] == 'projekte') {
      return _json(res, await ablage.alleProjektIds());
    }
    if (s.length == 1 && s[0] == 'schlagworte') {
      if (m == 'GET') return _json(res, ablage.schlagworte.alsJson());
      if (m == 'PUT') {
        final neu = await ablage.schlagworte.uebernehmen(await _jsonLesen(req) as Map<String, dynamic>);
        return _json(res, {'uebernommen': neu});
      }
    }
    if (m == 'POST' && s.length == 1 && s[0] == 'fertig') {
      final bericht = await _jsonLesen(req) as Map<String, dynamic>;
      ablage.aenderungen.value++;
      nachAbgleich?.call(bericht);
      return _json(res, {'ok': true});
    }
    if (s.length >= 3 && s[0] == 'projekt' && projektIdMuster.hasMatch(s[1])) {
      final store = await ProjektStore.fuerAbgleich(ablage.projektOrdner(s[1]), ablage.geraetId);
      try {
        return await _projekt(req, res, store, s.sublist(2));
      } finally {
        await store.schliessen();
      }
    }
    res.statusCode = HttpStatus.notFound;
  }

  Future<void> _projekt(HttpRequest req, HttpResponse res, ProjektStore store, List<String> s) async {
    final m = req.method;
    if (s.length == 1 && s[0] == 'zeilen') {
      if (m == 'GET') return _json(res, await store.alleZeilen());
      if (m == 'POST') {
        final n = await store.zeilenUebernehmen(zeilenAusJson(await _jsonLesen(req)));
        return _json(res, {'uebernommen': n});
      }
    }
    if (m == 'GET' && s.length == 1 && s[0] == 'dateien') {
      final d = await store.vorhandeneDateien();
      return _json(res, {for (final e in d.entries) e.key: e.value.toList()});
    }
    if (s.length == 3 && s[0] == 'datei') {
      final pfad = store.dateiPfad(s[1], s[2]);
      if (pfad == null) {
        res.statusCode = HttpStatus.badRequest;
        return;
      }
      if (m == 'GET') {
        final datei = File(pfad);
        if (!await datei.exists()) {
          res.statusCode = HttpStatus.notFound;
          return;
        }
        res.headers.contentType = ContentType.binary;
        res.contentLength = await datei.length();
        await res.addStream(datei.openRead());
        return;
      }
      if (m == 'PUT') {
        // Erst in eine .teil-Datei schreiben, damit abgebrochene Übertragungen keine kaputten Dateien hinterlassen.
        await Directory(p.dirname(pfad)).create(recursive: true);
        final teil = File('$pfad.teil');
        final sink = teil.openWrite();
        await sink.addStream(req);
        await sink.close();
        await teil.rename(pfad);
        return _json(res, {'ok': true});
      }
    }
    res.statusCode = HttpStatus.notFound;
  }
}
