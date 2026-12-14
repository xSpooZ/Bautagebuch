import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/ui/format.dart';
import 'package:bautagebuch/ui/pin_marker.dart';
import 'package:bautagebuch/ui/pin_seite.dart';
import 'package:bautagebuch/ui/plan_seite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
      geschoss = await store.planSpeichern(g.id,
          bytes: Uint8List.fromList(img.encodePng(img.Image(width: 20, height: 10))), endung: 'png', breite: 2000, hoehe: 1000);
    });

    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: PlanSeite(store: store, geschoss: geschoss)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    // Plan füllt die Breite (1000 px) und ist 500 px hoch, vertikal zentriert im Planbereich.
    final planBereich = tester.getRect(find.byType(InteractiveViewer));
    final ziel = Offset(planBereich.left + 250, planBereich.center.dy + 125); // x = 0.25, y = 0.75
    await tester.tapAt(ziel);
    await tester.pumpAndSettle();
    expect(find.text('Neuer Pin an dieser Stelle'), findsOneWidget);

    await tester.tap(find.text('Pin ohne Foto setzen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(find.byType(PinSeite), findsOneWidget);
    expect(find.text('Pin 1 · EG'), findsOneWidget);

    late List pins;
    await tester.runAsync(() async => pins = await store.pins(geschoss.id as String));
    expect(pins.single.x, closeTo(0.25, 0.01));
    expect(pins.single.y, closeTo(0.75, 0.01));

    // Zurück zum Plan: Marker ist sichtbar.
    await tester.pageBack();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(find.byType(PinMarker), findsOneWidget);

    await tester.runAsync(() async {
      await store.schliessen();
      await tmp.delete(recursive: true);
    });
  });
}
