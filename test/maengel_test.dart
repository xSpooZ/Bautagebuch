import 'dart:io';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/models.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/export/excel_export.dart';
import 'package:bautagebuch/sync/ordner_abgleich.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tmp;
  late Ablage a;

  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('maengel');
    a = Ablage(p.join(tmp.path, 'a'));
    await a.init();
  });

  tearDown(() => tmp.delete(recursive: true));

  test('Mängel anlegen, erledigen, Übersicht, Löschen mit Pin, Abgleich und Excel', () async {
    final info = await a.projektAnlegen(name: 'Kita');
    final s = await a.oeffnen(info);
    final plan = await s.geschossAnlegen('EG');
    final pin = await s.pinAnlegen(plan.id, x: 0.2, y: 0.3);
    await s.pinSchlagworte(pin.id, {Kategorie.gewerk: 'Maler', Kategorie.zustand: 'Mangel'});
    final m1 = await s.mangelAnlegen(
      pin.id,
      titel: 'Riss <ausbessern> & streichen',
      frist: DateTime(2020, 1, 1),
      zustaendig: 'Firma Müller',
    );
    await s.mangelAnlegen(pin.id, titel: 'Nachkontrolle', zustaendig: 'Ich');

    expect((await s.maengel(pin.id)).first.ueberfaellig, isTrue);
    expect(await s.offeneMaengel(plan.id), {pin.id: 2});
    expect(await s.zustaendige(), ['Firma Müller', 'Ich']);

    await s.mangelErledigt(m1.id, true);
    final liste = await s.maengel(pin.id);
    expect(liste.last.erledigt, isTrue);
    expect(liste.last.ueberfaellig, isFalse);
    expect(await s.offeneMaengel(plan.id), {pin.id: 1});
    expect((await s.alleMaengel()).length, 2);

    // Excel: gültige ZIP-Datei mit zwei Blättern.
    final xlsx = await excelExport(s);
    final ausgabe = Platform.environment['EXCEL_AUSGABE'];
    if (ausgabe != null) await File(ausgabe).writeAsBytes(xlsx);
    expect(xlsx.sublist(0, 2), [0x50, 0x4B]);

    // Abgleich über Ordner bringt die Mängel mit.
    final b = Ablage(p.join(tmp.path, 'b'));
    await b.init();
    final drive = p.join(tmp.path, 'drive');
    await Directory(drive).create();
    await s.schliessen();
    await OrdnerAbgleich(a, drive).abgleichen();
    await OrdnerAbgleich(b, drive).abgleichen();
    final sb = await b.oeffnen((await b.projekte()).single);
    expect((await sb.alleMaengel()).map((e) => e.mangel.titel).toSet(), {
      'Riss <ausbessern> & streichen',
      'Nachkontrolle',
    });
    await sb.schliessen();

    // Pin löschen entfernt seine Mängel.
    final s2 = await a.oeffnen(info);
    await s2.pinLoeschen(pin.id);
    expect(await s2.alleMaengel(), isEmpty);
    await s2.schliessen();
  });
}
