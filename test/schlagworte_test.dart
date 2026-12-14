import 'dart:io';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/models.dart';
import 'package:bautagebuch/data/plan_filter.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/data/schlagworte.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tmp;

  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });
  setUp(() async => tmp = await Directory.systemTemp.createTemp('bautagebuch_sw'));
  tearDown(() => tmp.delete(recursive: true));

  test('Schlagwortlisten: Standard, ändern, speichern, neu laden', () async {
    final pfad = p.join(tmp.path, 'schlagworte.json');
    final s = await Schlagworte.laden(pfad);
    expect(s.werte(Kategorie.zustand), contains('Mangel'));
    expect(s.farbe('Mangel'), zustandFarben[3]);

    await s.hinzufuegen(Kategorie.gewerk, 'Gerüstbau');
    await s.umbenennen(Kategorie.zustand, 'Mangel', 'Schaden');
    await s.farbeSetzen('Schaden', zustandFarben[5]);
    await s.entfernen(Kategorie.bauteil, 'Treppe');
    await s.verschieben(Kategorie.zustand, 0, 1);

    final neu = await Schlagworte.laden(pfad);
    expect(neu.werte(Kategorie.gewerk).last, 'Gerüstbau');
    expect(neu.werte(Kategorie.zustand), isNot(contains('Mangel')));
    expect(neu.farbe('Schaden'), zustandFarben[5]);
    expect(neu.werte(Kategorie.bauteil), isNot(contains('Treppe')));
    expect(neu.werte(Kategorie.zustand)[1], 'In Ordnung');
  });

  test('Schlagworte am Pin speichern und filtern', () async {
    final ablage = Ablage(tmp.path);
    await ablage.init();
    final store = await ablage.oeffnen(await ablage.projektAnlegen(name: 'P'));
    final plan = await store.geschossAnlegen('Heizung');
    final a = await store.pinAnlegen(plan.id, x: 0.1, y: 0.1);
    final b = await store.pinAnlegen(plan.id, x: 0.2, y: 0.2);
    await store.pinSchlagworte(a.id, {Kategorie.gewerk: 'Heizung', Kategorie.zustand: 'Mangel'});
    await store.pinSchlagworte(b.id, {Kategorie.gewerk: 'Elektro'});
    await store.pinSchlagworte(b.id, {Kategorie.gewerk: ''});

    final pins = await store.pins(plan.id);
    final pa = pins.firstWhere((x) => x.id == a.id);
    final pb = pins.firstWhere((x) => x.id == b.id);
    expect(pa.gewerk, 'Heizung');
    expect(pa.zustand, 'Mangel');
    expect(pb.gewerk, isNull);

    final f = PlanFilter();
    expect(f.passt(pa, null) && f.passt(pb, null), isTrue);
    f.werte[Kategorie.zustand]!.add('Mangel');
    expect(f.passt(pa, null), isTrue);
    expect(f.passt(pb, null), isFalse);
    f.werte[Kategorie.zustand]!.add(PlanFilter.ohne);
    expect(f.passt(pb, null), isTrue);
    expect(f.anzahlAktiv, 1);

    f.zuruecksetzen();
    final gestern = DateTime.now().subtract(const Duration(days: 1));
    f.bis = gestern;
    expect(f.passt(pa, null), isFalse, reason: 'Pin wurde heute angelegt');
    expect(f.passt(pa, PinInfo(fotoAnzahl: 1, erstesFoto: gestern)), isTrue, reason: 'Foto von gestern zählt');
    await store.schliessen();
  });
}
