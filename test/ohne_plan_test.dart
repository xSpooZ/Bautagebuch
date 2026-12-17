import 'dart:io';

import 'package:bautagebuch/bericht/pdf_bericht.dart';
import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/export/excel_export.dart';
import 'package:bautagebuch/sync/foto_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'bericht_test.dart' show bild, verkleinern;

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  test('Eintrag ohne Plan: anlegen, in Export/Bericht, auf Plan setzen und wieder lösen', () async {
    final tmp = await Directory.systemTemp.createTemp('ohneplan');
    final a = Ablage(p.join(tmp.path, 'a'));
    await a.init();
    final info = await a.projektAnlegen(name: 'Altbau');
    final s = await a.oeffnen(info);
    final plan = await s.geschossAnlegen('EG');
    await s.planSpeichern(plan.id, bytes: bild(400, 300, 50), endung: 'jpg', breite: 400, hoehe: 300);
    final aufPlan = await s.pinAnlegen(plan.id, x: 0.5, y: 0.5);
    final ohne = await s.pinAnlegen(ProjektStore.ohnePlanId, x: 0, y: 0);
    await s.pinNotiz(ohne.id, 'Allgemeiner Zustand Dach');
    await s.fotoHinzufuegen(ohne.id, bytes: bild(600, 400, 120), dateiname: 'dach.jpg');
    await s.mangelAnlegen(ohne.id, titel: 'Dachrinne reinigen');

    expect(ohne.nummer, aufPlan.nummer + 1);
    expect((await s.pins(ProjektStore.ohnePlanId)).single.id, ohne.id);
    expect((await s.pins(plan.id)).single.id, aufPlan.id);
    expect((await s.alleMaengel()).single.plan.name, 'Ohne Plan');

    // Foto-Export legt einen Ordner „Ohne Plan“ an.
    final ziel = p.join(tmp.path, 'export');
    await Directory(ziel).create();
    await FotoExport(a, info, ziel).exportieren();
    expect(Directory(p.join(ziel, 'Altbau', 'Ohne Plan')).listSync().length, 1);

    // Excel und Bericht laufen durch.
    expect((await excelExport(s)).length, greaterThan(1000));
    final pdf = await PdfBericht(
      store: s,
      schlagworte: a.schlagworte,
      verkleinern: verkleinern,
      schriftNormal: await File('assets/fonts/LiberationSans-Regular.ttf').readAsBytes(),
      schriftFett: await File('assets/fonts/LiberationSans-Bold.ttf').readAsBytes(),
    ).erzeugen(BerichtOptionen(planIds: [plan.id, ProjektStore.ohnePlanId]));
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');

    // Auf Plan setzen, dann wieder lösen.
    await s.pinZuordnen(ohne.id, plan.id, x: 0.2, y: 0.8);
    expect((await s.pins(plan.id)).length, 2);
    expect(await s.pins(ProjektStore.ohnePlanId), isEmpty);
    final gesetzt = (await s.pin(ohne.id))!;
    expect(gesetzt.x, closeTo(0.2, 1e-9));
    expect((await s.alleMaengel()).single.plan.name, 'EG');
    await s.pinZuordnen(ohne.id, ProjektStore.ohnePlanId);
    expect((await s.pins(ProjektStore.ohnePlanId)).single.id, ohne.id);

    await s.schliessen();
    await tmp.delete(recursive: true);
  });

  test('Bildhilfe', () => expect(img.decodeJpg(bild(10, 10, 1)), isNotNull));
}
