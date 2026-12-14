import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/models.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/sync/foto_export.dart';
import 'package:bautagebuch/sync/ordner_abgleich.dart';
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
  late Ablage buero;
  late Ablage laptop;
  late String drive;

  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('bautagebuch_ordner');
    buero = Ablage(p.join(tmp.path, 'buero'));
    laptop = Ablage(p.join(tmp.path, 'laptop'));
    await buero.init();
    await laptop.init();
    drive = p.join(tmp.path, 'drive');
    await Directory(drive).create();
  });

  tearDown(() => tmp.delete(recursive: true));

  Future<String> abgleich(Ablage a) async => (await OrdnerAbgleich(a, drive).abgleichen()).text;

  test('Zwei PCs gleichen sich über den Ordner ab, auch bei Offline-Änderungen', () async {
    final info = await buero.projektAnlegen(name: 'Schule');
    var s = await buero.oeffnen(info);
    final plan = await s.geschossAnlegen('EG');
    await s.planSpeichern(plan.id, bytes: jpg(10), endung: 'jpg', breite: 300, hoehe: 200);
    final pin = await s.pinAnlegen(plan.id, x: 0.5, y: 0.5);
    await s.fotoHinzufuegen(pin.id, bytes: jpg(200), dateiname: 'a.jpg');
    await s.schliessen();

    expect(await abgleich(buero), contains('in den Abgleichordner'));
    expect(await abgleich(laptop), contains('aus dem Abgleichordner'));

    final lp = (await laptop.projekte()).single;
    expect(lp.name, 'Schule');
    var l = await laptop.oeffnen(lp);
    final lpPlan = (await l.geschosse()).single;
    expect(File(l.planPfad(lpPlan)).existsSync(), isTrue);
    final lpPin = (await l.pins(lpPlan.id)).single;
    expect(File(l.fotoPfad((await l.fotos(lpPin.id)).single)).existsSync(), isTrue);

    // Beide ändern offline verschiedene Dinge.
    await l.pinNotiz(lpPin.id, 'Riss in der Wand');
    final neuerPin = await l.pinAnlegen(lpPlan.id, x: 0.1, y: 0.1);
    await l.schliessen();
    s = await buero.oeffnen(info);
    await s.geschossUmbenennen(plan.id, 'Erdgeschoss');
    await s.schliessen();

    await abgleich(laptop);
    await abgleich(buero);
    await abgleich(laptop);

    for (final a in [buero, laptop]) {
      final st = await a.oeffnen((await a.projekte()).single);
      final g = (await st.geschosse()).single;
      expect(g.name, 'Erdgeschoss');
      final pins = await st.pins(g.id);
      expect(pins.length, 2);
      expect(pins.firstWhere((x) => x.id == pin.id).notiz, 'Riss in der Wand');
      expect(pins.any((x) => x.id == neuerPin.id), isTrue);
      await st.schliessen();
    }

    // Nichts mehr zu tun.
    expect(await abgleich(buero), startsWith('Alles war schon aktuell'));
  });

  test('Foto-Export legt lesbare Namen ab und spiegelt Änderungen', () async {
    final info = await buero.projektAnlegen(name: 'Schule: Neubau');
    final s = await buero.oeffnen(info);
    final plan = await s.geschossAnlegen('EG');
    await s.planSpeichern(plan.id, bytes: jpg(10), endung: 'png', breite: 300, hoehe: 200);
    final pin = await s.pinAnlegen(plan.id, x: 0.5, y: 0.5);
    await s.pinSchlagworte(pin.id, {Kategorie.gewerk: 'Elektro'});
    final f1 = await s.fotoHinzufuegen(pin.id, bytes: jpg(100), dateiname: 'a.jpg');
    await s.fotoHinzufuegen(pin.id, bytes: jpg(200), dateiname: 'b.jpg');

    final ziel = p.join(tmp.path, 'export');
    await Directory(ziel).create();
    expect(await FotoExport(buero, ziel).exportieren(), 3);

    final ordner = Directory(p.join(ziel, 'Bautagebuch-Fotos', 'Schule_ Neubau', 'EG'));
    List<String> namen() => [for (final e in ordner.listSync()) p.basename(e.path)]..sort();
    expect(namen(), contains('_Plan.png'));
    expect(namen().where((n) => n.startsWith('Pin 001 – Elektro – ')).length, 2);
    expect(namen().any((n) => n.endsWith(' (1).jpg')), isTrue);

    // Unverändert: nichts kopiert.
    expect(await FotoExport(buero, ziel).exportieren(), 0);

    // Foto löschen und Gewerk ändern: Export folgt.
    await s.fotoLoeschen(f1.id);
    await s.pinSchlagworte(pin.id, {Kategorie.gewerk: 'Sanitär'});
    await s.schliessen();
    await FotoExport(buero, ziel).exportieren();
    expect(namen().length, 2);
    expect(namen().where((n) => n.startsWith('Pin 001 – Sanitär – ')).length, 1);
  });
}
