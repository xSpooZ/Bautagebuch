import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/models.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/sync/foto_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List jpg(int farbe) {
  final b = img.Image(width: 300, height: 200);
  img.fill(b, color: img.ColorRgb8(farbe, 100, 50));
  return Uint8List.fromList(img.encodeJpg(b));
}

void main() {
  late Directory tmp;
  late Ablage a;

  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('bautagebuch_export');
    a = Ablage(p.join(tmp.path, 'pc'));
    await a.init();
  });

  tearDown(() => tmp.delete(recursive: true));

  test('Foto-Export: Plan mit Pins, ein Ordner je Pin, Pins als CSV, Änderungen gespiegelt', () async {
    final info = await a.projektAnlegen(name: 'Schule: Neubau');
    final s = await a.oeffnen(info);
    final plan = await s.geschossAnlegen('EG');
    await s.planSpeichern(plan.id, bytes: jpg(10), endung: 'png', breite: 300, hoehe: 200);
    final pin = await s.pinAnlegen(plan.id, x: 0.5, y: 0.5);
    await s.pinSchlagworte(pin.id, {
      Kategorie.gewerk: 'Elektro',
      Kategorie.bauteil: 'Wand',
      Kategorie.zustand: 'Mangel',
    });
    await s.pinNotiz(pin.id, 'Kabel lose; "dringend"\nbitte prüfen');
    await s.mangelAnlegen(pin.id, titel: 'Abdeckung fehlt');
    final f1 = await s.fotoHinzufuegen(pin.id, bytes: jpg(100), dateiname: 'a.jpg');
    await s.fotoHinzufuegen(pin.id, bytes: jpg(200), dateiname: 'b.jpg');
    final leer = await s.pinAnlegen(plan.id, x: 0.2, y: 0.8);

    final ziel = p.join(tmp.path, 'export');
    await Directory(ziel).create();
    // 2 Fotos, Planbild, Pins.csv, Mängel.csv
    expect(await FotoExport(a, info, ziel).exportieren(), 5);

    final projekt = p.join(ziel, 'Schule_ Neubau');
    final eg = Directory(p.join(projekt, 'EG'));
    final pinOrdner = Directory(p.join(eg.path, 'Pin 001 – Elektro – Wand'));
    List<String> namen(Directory d) => [for (final e in d.listSync()) p.basename(e.path)]..sort();
    expect(namen(eg), ['Pin 001 – Elektro – Wand', '_Plan mit Pins.jpg']);
    expect(namen(pinOrdner).length, 2);
    expect(namen(pinOrdner).every((n) => n.startsWith('Pin 001 – ') && n.endsWith('.jpg')), isTrue);

    final planBild = img.decodeJpg(File(p.join(eg.path, '_Plan mit Pins.jpg')).readAsBytesSync())!;
    expect(planBild.width, greaterThanOrEqualTo(1600)); // kleiner Plan wird vergrößert
    // In der Mitte sitzt Pin 1 in der Zustandsfarbe „Mangel“ (rot), der Plan ist dunkel.
    final mitte = planBild.getPixel(planBild.width ~/ 2 - 10, planBild.height ~/ 2);
    expect(mitte.r, greaterThan(150));

    final csvBytes = File(p.join(projekt, 'Pins.csv')).readAsBytesSync();
    expect(csvBytes.take(3), [0xEF, 0xBB, 0xBF]); // UTF-8-BOM, damit Excel Umlaute richtig zeigt
    final csv = utf8.decode(csvBytes);
    expect(csv, contains('Plan;Pin;Bezeichnung;Gewerk'));
    expect(csv, contains('EG;1;Pin 001 – Elektro – Wand;Elektro;Wand;;Mangel;;'));
    expect(csv, contains('"Kabel lose; ""dringend""\nbitte prüfen"'));
    expect(csv, contains('EG;2;Pin 002;'));
    expect(File(p.join(projekt, 'Mängel.csv')).readAsStringSync(), contains('Abdeckung fehlt;;;;offen'));

    // Unverändert: nichts geschrieben.
    expect(await FotoExport(a, info, ziel).exportieren(), 0);

    // Pin verschieben: nur das Planbild und die CSV werden neu geschrieben.
    await s.pinVerschieben(leer.id, 0.3, 0.7);
    expect(await FotoExport(a, info, ziel).exportieren(), 2);

    // Foto löschen und Gewerk ändern: Export folgt.
    await s.fotoLoeschen(f1.id);
    await s.pinSchlagworte(pin.id, {Kategorie.gewerk: 'Sanitär'});
    await s.schliessen();
    await FotoExport(a, info, ziel).exportieren();
    expect(namen(eg), ['Pin 001 – Sanitär – Wand', '_Plan mit Pins.jpg']);
    expect(namen(Directory(p.join(eg.path, 'Pin 001 – Sanitär – Wand'))), [startsWith('Pin 001 – ')]);
  });

  test('Foto-Export räumt das alte Format (Fotos direkt im Planordner) auf', () async {
    final info = await a.projektAnlegen(name: 'Alt');
    final s = await a.oeffnen(info);
    final plan = await s.geschossAnlegen('EG');
    final pin = await s.pinAnlegen(plan.id, x: 0.5, y: 0.5);
    final f = await s.fotoHinzufuegen(pin.id, bytes: jpg(100), dateiname: 'a.jpg');
    await s.schliessen();
    final wurzel = p.join(tmp.path, 'export', 'Alt');
    await Directory(p.join(wurzel, 'EG')).create(recursive: true);
    File(p.join(wurzel, 'EG', 'Pin 001 – 2026-12-14.jpg')).writeAsBytesSync([1, 2, 3]);
    File(p.join(wurzel, '.bautagebuch-export.json'))
        .writeAsStringSync('{"foto:${f.id}": "EG/Pin 001 – 2026-12-14.jpg"}');

    await FotoExport(a, info, p.join(tmp.path, 'export')).exportieren();
    expect(File(p.join(wurzel, 'EG', 'Pin 001 – 2026-12-14.jpg')).existsSync(), isFalse);
    expect(Directory(p.join(wurzel, 'EG', 'Pin 001')).listSync().length, 1);
  });
}
