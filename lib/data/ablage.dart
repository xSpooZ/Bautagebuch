import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'models.dart';
import 'projekt_store.dart';

/// Verwaltet den Wurzelordner, in dem alle Projekte als Unterordner liegen.
///
/// Aufbau:
/// ```
/// <wurzel>/
///   geraet.json            ID dieses Geräts (für den späteren Abgleich)
///   Projekte/<projekt-id>/ ein Ordner pro Projekt, siehe [ProjektStore]
/// ```
class Ablage {
  Ablage(this.wurzel);

  final String wurzel;
  String? _geraetId;

  String get projekteOrdner => p.join(wurzel, 'Projekte');

  Future<void> init() async {
    await Directory(projekteOrdner).create(recursive: true);
    final datei = File(p.join(wurzel, 'geraet.json'));
    if (await datei.exists()) {
      final json = jsonDecode(await datei.readAsString()) as Map<String, dynamic>;
      _geraetId = json['id'] as String;
    } else {
      _geraetId = const Uuid().v4();
      await datei.writeAsString(jsonEncode({'id': _geraetId}));
    }
  }

  String get geraetId {
    final id = _geraetId;
    if (id == null) throw StateError('Ablage.init() wurde nicht aufgerufen');
    return id;
  }

  /// Alle Projekte, neueste zuerst. Gelöschte Projekte werden ausgelassen.
  Future<List<ProjektInfo>> projekte() async {
    final ordner = Directory(projekteOrdner);
    final liste = <ProjektInfo>[];
    await for (final eintrag in ordner.list()) {
      if (eintrag is! Directory) continue;
      if (!await File(p.join(eintrag.path, ProjektStore.dbName)).exists()) continue;
      final store = await ProjektStore.oeffnen(eintrag.path, geraetId);
      try {
        if (await store.istGeloescht()) continue;
        liste.add(await store.info());
      } finally {
        await store.schliessen();
      }
    }
    liste.sort((a, b) => b.angelegtAm.compareTo(a.angelegtAm));
    return liste;
  }

  Future<ProjektInfo> projektAnlegen({required String name, String adresse = ''}) async {
    final id = const Uuid().v4();
    final ordner = p.join(projekteOrdner, id);
    final store = await ProjektStore.anlegen(ordner, geraetId, id: id, name: name, adresse: adresse);
    try {
      return await store.info();
    } finally {
      await store.schliessen();
    }
  }

  Future<ProjektStore> oeffnen(ProjektInfo projekt) => ProjektStore.oeffnen(projekt.ordner, geraetId);
}
