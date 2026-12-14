import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/models.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/data/schlagworte.dart';
import 'package:bautagebuch/ui/format.dart';
import 'package:bautagebuch/ui/pin_marker.dart';
import 'package:bautagebuch/ui/pin_seite.dart';
import 'package:bautagebuch/ui/foto_quellen.dart';
import 'package:bautagebuch/ui/plan_seite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Wartet, bis echte Datei- und Datenbankarbeit fertig ist und [finder] etwas findet.
Future<void> warteAuf(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Zeitüberschreitung beim Warten auf $finder');
}

Future<void> warteBisWeg(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    if (finder.evaluate().isEmpty) return;
  }
  fail('Zeitüberschreitung: $finder verschwindet nicht');
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  test('Richtung als Text', () {
    expect(richtungText(null), 'keine');
    expect(richtungText(0), '0° (oben)');
    expect(richtungText(90), '90° (rechts)');
    expect(richtungText(225), '225° (unten links)');
  });

  testWidgets('Antippen setzt Pin an der richtigen Stelle, Pin-Seite öffnet sich', (tester) async {
    late Directory tmp;
    late ProjektStore store;
    late dynamic geschoss;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('bautagebuch_ui');
      final ablage = Ablage(tmp.path);
      await ablage.init();
      store = await ablage.oeffnen(await ablage.projektAnlegen(name: 'P'));
      final g = await store.geschossAnlegen('EG');
      // Plan-Seitenverhältnis 2:1 (Bildinhalt im Test klein).
      geschoss = await store.planSpeichern(
        g.id,
        bytes: Uint8List.fromList(img.encodePng(img.Image(width: 20, height: 10))),
        endung: 'png',
        breite: 2000,
        hoehe: 1000,
      );
    });

    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: PlanSeite(store: store, geschoss: geschoss, schlagworte: Schlagworte.standard()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    // Plan füllt die Breite (1000 px) und ist 500 px hoch, vertikal zentriert im Planbereich.
    final planBereich = tester.getRect(find.byType(InteractiveViewer));
    final ziel = Offset(planBereich.left + 250, planBereich.center.dy + 125); // x = 0.25, y = 0.75
    await tester.tapAt(ziel);
    await tester.pumpAndSettle();
    expect(find.text('Neuer Pin an dieser Stelle'), findsOneWidget);

    await tester.tap(find.text('Pin ohne Foto setzen'));
    await warteAuf(tester, find.byType(PinSeite));
    expect(find.text('Pin 1 · EG'), findsOneWidget);

    late List pins;
    await tester.runAsync(() async => pins = await store.pins(geschoss.id as String));
    expect(pins.single.x, closeTo(0.25, 0.01));
    expect(pins.single.y, closeTo(0.75, 0.01));

    // Notiz eintragen, speichern: zurück auf dem Plan, Marker sichtbar.
    await tester.scrollUntilVisible(
      find.byType(TextField),
      200,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    await tester.enterText(find.byType(TextField), 'Riss');
    await tester.tap(find.text('Speichern'));
    await warteAuf(tester, find.byType(PinMarker));
    await tester.runAsync(() async => pins = await store.pins(geschoss.id as String));
    expect(pins.single.notiz, 'Riss');

    // Bestehenden Pin öffnen, Notiz ändern, Abbrechen: Änderung wird verworfen.
    // Erst warten, bis Bild und Layout stehen, dann antippen (auf langsamen CI-Rechnern ggf. mehrmals).
    for (var versuch = 0; versuch < 5 && find.byType(PinSeite).evaluate().isEmpty; versuch++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(PinMarker)));
      await tester.pumpAndSettle();
    }
    await warteAuf(tester, find.byType(PinSeite));
    await tester.scrollUntilVisible(
      find.byType(TextField),
      200,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    await tester.enterText(find.byType(TextField), 'Anders');
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Verwerfen'));
    await warteBisWeg(tester, find.byType(PinSeite));
    await tester.runAsync(() async => pins = await store.pins(geschoss.id as String));
    expect(pins.single.notiz, 'Riss');

    // Neuer Pin, sofort Abbrechen: Pin wird wieder entfernt.
    await tester.tapAt(Offset(planBereich.left + 700, planBereich.center.dy));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin ohne Foto setzen'));
    await warteAuf(tester, find.text('Abbrechen'));
    await tester.tap(find.text('Abbrechen'));
    await warteBisWeg(tester, find.byType(PinSeite));
    await tester.runAsync(() async => pins = await store.pins(geschoss.id as String));
    expect(pins.length, 1);

    // Laufende Ladevorgänge der Seite abwarten, Seite entfernen, dann erst schließen.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await store.schliessen();
      await tmp.delete(recursive: true);
    });
  });

  testWidgets('Zustand am Pin wählen und speichern, Filter blendet Pins aus', (tester) async {
    late Directory tmp;
    late ProjektStore store;
    late dynamic plan;
    late dynamic pin;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('bautagebuch_sw_ui');
      final ablage = Ablage(tmp.path);
      await ablage.init();
      store = await ablage.oeffnen(await ablage.projektAnlegen(name: 'P'));
      final g = await store.geschossAnlegen('Heizung');
      plan = await store.planSpeichern(
        g.id,
        bytes: Uint8List.fromList(img.encodePng(img.Image(width: 20, height: 10))),
        endung: 'png',
        breite: 2000,
        hoehe: 1000,
      );
      pin = await store.pinAnlegen(g.id, x: 0.5, y: 0.5);
      await store.pinAnlegen(g.id, x: 0.2, y: 0.2);
    });
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sw = Schlagworte.standard();

    await tester.pumpWidget(
      MaterialApp(
        home: PinSeite(store: store, pin: pin, geschossName: 'Heizung', schlagworte: sw),
      ),
    );
    // Schlagworte sind eingeklappt: erst aufklappen.
    await warteAuf(tester, find.text('Keine gewählt'));
    await tester.tap(find.text('Schlagworte'));
    await warteAuf(tester, find.text('Zustand'));
    await tester.tap(find.text('Zustand'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mangel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    late List pins;
    await tester.runAsync(() async => pins = await store.pins(plan.id as String));
    expect(pins.firstWhere((p) => p.id == pin.id).zustand, 'Mangel');

    // Plan zeigt Legende; Filter auf „Mangel“ lässt nur einen Pin übrig.
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: PlanSeite(store: store, geschoss: plan, schlagworte: sw),
      ),
    );
    await warteAuf(tester, find.byType(PinMarker));
    expect(find.byType(PinMarker), findsNWidgets(2));
    expect(find.text('Mangel (1)'), findsOneWidget);
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Mangel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(find.byType(PinMarker), findsOneWidget);
    expect(find.textContaining('1 von 2 Pins sichtbar'), findsOneWidget);

    // Laufende Ladevorgänge der Seite abwarten, Seite entfernen, dann erst schließen.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await store.schliessen();
      await tmp.delete(recursive: true);
    });
  });

  testWidgets('Querformat am Handy: Pin ohne Foto lässt sich setzen', (tester) async {
    late Directory tmp;
    late ProjektStore store;
    late dynamic geschoss;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('bautagebuch_quer');
      final ablage = Ablage(tmp.path);
      await ablage.init();
      store = await ablage.oeffnen(await ablage.projektAnlegen(name: 'P'));
      final g = await store.geschossAnlegen('EG');
      geschoss = await store.planSpeichern(
        g.id,
        bytes: Uint8List.fromList(img.encodePng(img.Image(width: 20, height: 10))),
        endung: 'png',
        breite: 2000,
        hoehe: 1000,
      );
    });

    // Wie am Handy: mit Kamera-Eintrag. Samsung A54 quer: etwa 900 x 415 logische Pixel.
    kameraErzwingen = true;
    addTearDown(() => kameraErzwingen = null);
    tester.view.physicalSize = const Size(2340, 1080);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: PlanSeite(store: store, geschoss: geschoss, schlagworte: Schlagworte.standard()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    await tester.tapAt(tester.getCenter(find.byType(InteractiveViewer)));
    await tester.pumpAndSettle();
    final eintrag = find.text('Pin ohne Foto setzen');
    await tester.ensureVisible(eintrag);
    await tester.pumpAndSettle();
    await tester.tap(eintrag);
    await warteAuf(tester, find.byType(PinSeite));
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await store.schliessen();
      await tmp.delete(recursive: true);
    });
  });

  testWidgets('Eintrag ohne Plan wird mit einem Tippen auf den Plan gesetzt', (tester) async {
    late Directory tmp;
    late ProjektStore store;
    late dynamic geschoss;
    late Pin eintrag;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('bautagebuch_platz');
      final ablage = Ablage(tmp.path);
      await ablage.init();
      store = await ablage.oeffnen(await ablage.projektAnlegen(name: 'P'));
      final g = await store.geschossAnlegen('EG');
      geschoss = await store.planSpeichern(
        g.id,
        bytes: Uint8List.fromList(img.encodePng(img.Image(width: 20, height: 10))),
        endung: 'png',
        breite: 2000,
        hoehe: 1000,
      );
      eintrag = await store.pinAnlegen(ProjektStore.ohnePlanId, x: 0, y: 0);
    });
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: PlanSeite(store: store, geschoss: geschoss, schlagworte: Schlagworte.standard(), platzieren: eintrag),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(find.textContaining('Tippe auf die neue Position'), findsOneWidget);

    final bereich = tester.getRect(find.byType(InteractiveViewer));
    await tester.tapAt(Offset(bereich.left + 500, bereich.center.dy));
    await warteAuf(tester, find.byType(PinMarker));

    late List<Pin> pins;
    await tester.runAsync(() async => pins = await store.pins(geschoss.id as String));
    expect(pins.single.id, eintrag.id);
    expect(pins.single.x, closeTo(0.5, 0.02));

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await store.schliessen();
      await tmp.delete(recursive: true);
    });
  });
}
