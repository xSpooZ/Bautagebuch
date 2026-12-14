import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tmp;
  late Ablage ablage;

  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('bautagebuch_test');
    ablage = Ablage(tmp.path);
    await ablage.init();
  });

  tearDown(() => tmp.delete(recursive: true));

  test('Geräte-ID bleibt über Neustarts gleich', () async {
    final zweite = Ablage(tmp.path);
    await zweite.init();
    expect(zweite.geraetId, ablage.geraetId);
  });

  test('Projekt anlegen, auflisten, umbenennen, löschen', () async {
    expect(await ablage.projekte(), isEmpty);
    final projekt = await ablage.projektAnlegen(name: 'Musterstraße 12', adresse: 'Berlin');
    expect(Directory(p.join(projekt.ordner, 'grundrisse')).existsSync(), isTrue);

    var liste = await ablage.projekte();
    expect(liste.single.name, 'Musterstraße 12');
    expect(liste.single.adresse, 'Berlin');

    final store = await ablage.oeffnen(projekt);
    await store.umbenennen(name: 'Musterstraße 14', adresse: '');
    await store.schliessen();
    liste = await ablage.projekte();
    expect(liste.single.name, 'Musterstraße 14');

    final store2 = await ablage.oeffnen(projekt);
    await store2.loeschen();
    await store2.schliessen();
    expect(await ablage.projekte(), isEmpty);
    expect(Directory(projekt.ordner).existsSync(), isTrue, reason: 'Ordner bleibt für Abgleich erhalten');
  });

  test('Geschosse anlegen, sortieren, Plan speichern, löschen', () async {
    final projekt = await ablage.projektAnlegen(name: 'Test');
    final store = await ablage.oeffnen(projekt);
    final eg = await store.geschossAnlegen('Erdgeschoss');
    final og = await store.geschossAnlegen('1. OG');
    expect((await store.geschosse()).map((g) => g.name), ['Erdgeschoss', '1. OG']);
    expect(eg.hatPlan, isFalse);

    final mitPlan = await store.planSpeichern(
      eg.id,
      bytes: Uint8List.fromList([1, 2, 3]),
      endung: 'png',
      breite: 800,
      hoehe: 600,
    );
    expect(mitPlan.hatPlan, isTrue);
    expect(mitPlan.planBreite, 800);
    expect(File(store.planPfad(mitPlan)).readAsBytesSync(), [1, 2, 3]);

    await store.geschossUmbenennen(og.id, 'Obergeschoss');
    await store.geschossLoeschen(eg.id);
    expect((await store.geschosse()).map((g) => g.name), ['Obergeschoss']);
    await store.schliessen();
  });
}
