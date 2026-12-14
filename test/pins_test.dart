import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List testJpg({int breite = 1200, int hoehe = 900}) {
  final bild = img.Image(width: breite, height: hoehe);
  img.fill(bild, color: img.ColorRgb8(200, 120, 40));
  return Uint8List.fromList(img.encodeJpg(bild));
}

void main() {
  late Directory tmp;
  late Ablage ablage;

  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('bautagebuch_pins');
    ablage = Ablage(tmp.path);
    await ablage.init();
  });

  tearDown(() => tmp.delete(recursive: true));

  test('Pins anlegen, nummerieren, ändern, löschen', () async {
    final store = await ablage.oeffnen(await ablage.projektAnlegen(name: 'P'));
    final eg = await store.geschossAnlegen('EG');
    final og = await store.geschossAnlegen('OG');
    final a = await store.pinAnlegen(eg.id, x: 0.25, y: 0.5);
    final b = await store.pinAnlegen(og.id, x: 1.4, y: -0.2);
    expect(a.nummer, 1);
    expect(b.nummer, 2, reason: 'Nummern laufen projektweit');
    expect(b.x, 1.0);
    expect(b.y, 0.0);

    await store.pinRichtung(a.id, 450);
    await store.pinNotiz(a.id, 'Riss in der Wand');
    await store.pinVerschieben(a.id, 0.3, 0.6);
    final a2 = (await store.pin(a.id))!;
    expect(a2.richtung, 90);
    expect(a2.notiz, 'Riss in der Wand');
    expect(a2.x, closeTo(0.3, 1e-9));
    await store.pinRichtung(a.id, null);
    expect((await store.pin(a.id))!.richtung, isNull);

    expect((await store.pins(eg.id)).map((p) => p.nummer), [1]);
    await store.pinLoeschen(a.id);
    expect(await store.pins(eg.id), isEmpty);
    await store.schliessen();
  });

  test('Fotos speichern mit Vorschau, zählen, löschen', () async {
    final store = await ablage.oeffnen(await ablage.projektAnlegen(name: 'P'));
    final eg = await store.geschossAnlegen('EG');
    final pin = await store.pinAnlegen(eg.id, x: 0.5, y: 0.5);
    final datum = DateTime(2026, 3, 15, 10, 30);
    final f1 = await store.fotoHinzufuegen(pin.id, bytes: testJpg(), dateiname: 'IMG_1.JPG', ersatzDatum: datum);
    await store.fotoHinzufuegen(pin.id, bytes: testJpg(), dateiname: 'IMG_2.jpg');

    expect(f1.datei, endsWith('.jpg'));
    expect(f1.aufgenommenAm, datum);
    expect(File(store.fotoPfad(f1)).existsSync(), isTrue);
    final vorschau = img.decodeJpg(File(store.vorschauPfad(f1)).readAsBytesSync())!;
    expect(vorschau.width, 480);

    expect((await store.fotos(pin.id)).length, 2);
    expect(await store.fotoAnzahl(eg.id), {pin.id: 2});
    await store.fotoLoeschen(f1.id);
    expect((await store.fotos(pin.id)).length, 1);
    await store.pinLoeschen(pin.id);
    expect(await store.fotoAnzahl(eg.id), isEmpty);
    await store.schliessen();
  });

  test('Datenbank aus Etappe 1 wird auf Version 2 aktualisiert', () async {
    final ordner = p.join(tmp.path, 'alt');
    await Directory(ordner).create();
    final alt = await databaseFactoryFfi.openDatabase(
      p.join(ordner, ProjektStore.dbName),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE meta (schluessel TEXT PRIMARY KEY, wert TEXT NOT NULL, '
            'geaendert_am TEXT NOT NULL, geaendert_von TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE geschosse (id TEXT PRIMARY KEY, name TEXT NOT NULL, '
            'sortierung INTEGER NOT NULL, plan_datei TEXT, plan_breite INTEGER, plan_hoehe INTEGER, '
            'geaendert_am TEXT NOT NULL, geaendert_von TEXT NOT NULL, geloescht INTEGER NOT NULL DEFAULT 0)',
          );
        },
      ),
    );
    await alt.close();
    final store = await ProjektStore.oeffnen(ordner, 'geraet');
    final g = await store.geschossAnlegen('EG');
    final pin = await store.pinAnlegen(g.id, x: 0.1, y: 0.1);
    expect(pin.nummer, 1);
    await store.schliessen();
  });
}
