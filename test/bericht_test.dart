import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/bericht/pdf_bericht.dart';
import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/models.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List bild(int b, int h, int farbe) {
  final i = img.Image(width: b, height: h);
  img.fill(i, color: img.ColorRgb8(farbe, 120, 60));
  img.drawRect(i, x1: 10, y1: 10, x2: b - 10, y2: h - 10, color: img.ColorRgb8(0, 0, 0), thickness: 6);
  return Uint8List.fromList(img.encodeJpg(i));
}

Future<Uint8List> verkleinern(String pfad, int max) async {
  final i = img.decodeImage(await File(pfad).readAsBytes())!;
  final r = i.width >= i.height ? img.copyResize(i, width: max) : img.copyResize(i, height: max);
  return Uint8List.fromList(img.encodeJpg(r));
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  test('Bericht mit Plan, Pins und Fotos wird erzeugt', () async {
    final tmp = await Directory.systemTemp.createTemp('bericht');
    final ablage = Ablage(p.join(tmp.path, 'a'));
    await ablage.init();
    final info = await ablage.projektAnlegen(name: 'Grundschule Süd', adresse: 'Hauptstraße 1, 12345 Musterstadt');
    final s = await ablage.oeffnen(info);
    final plan = await s.geschossAnlegen('Heizung – Übersicht');
    await s.planSpeichern(plan.id, bytes: bild(1600, 1000, 230), endung: 'jpg', breite: 1600, hoehe: 1000);
    for (var i = 0; i < 5; i++) {
      final pin = await s.pinAnlegen(plan.id, x: 0.15 + i * 0.17, y: 0.3 + (i % 2) * 0.35);
      await s.pinRichtung(pin.id, i * 70.0);
      await s.pinSchlagworte(pin.id, {
        Kategorie.gewerk: 'Heizung',
        Kategorie.zustand: i.isEven ? 'Mangel' : 'In Ordnung',
      });
      await s.pinNotiz(pin.id, 'Pumpe prüfen – Ventil undicht, Druck 1,2 bar. Größe ÄÖÜ ß.');
      if (i == 1) {
        final m = await s.mangelAnlegen(
          pin.id,
          titel: 'Ventil tauschen',
          frist: DateTime(2026, 1, 10),
          zustaendig: 'Heizungsbau Weber',
        );
        await s.mangelAnlegen(
          pin.id,
          titel: 'Druck prüfen',
          beschreibung: 'Nach Tausch Anlage befüllen.',
          zustaendig: 'Ich',
        );
        await s.mangelErledigt(m.id, true);
      }
      for (var f = 0; f < i; f++) {
        await s.fotoHinzufuegen(
          pin.id,
          bytes: bild(f.isEven ? 1200 : 800, f.isEven ? 800 : 1200, 40 * f),
          dateiname: 'f$f.jpg',
        );
      }
    }
    final bericht = PdfBericht(
      store: s,
      schlagworte: ablage.schlagworte,
      verkleinern: verkleinern,
      schriftNormal: await File('assets/fonts/LiberationSans-Regular.ttf').readAsBytes(),
      schriftFett: await File('assets/fonts/LiberationSans-Bold.ttf').readAsBytes(),
    );
    final pdf = await bericht.erzeugen(BerichtOptionen(planIds: [plan.id]));
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    expect(pdf.length, greaterThan(20000));
    final ziel = Platform.environment['BERICHT_AUSGABE'];
    if (ziel != null) await File(ziel).writeAsBytes(pdf);

    final ohne = await bericht.erzeugen(BerichtOptionen(planIds: [plan.id], pinsOhneFotos: false));
    expect(ohne.length, lessThan(pdf.length));
    await s.schliessen();
    await tmp.delete(recursive: true);
  });

  test('Richtungstext', () {
    expect(PdfBericht.richtungText(0), 'oben (0°)');
    expect(PdfBericht.richtungText(95), 'rechts (95°)');
    expect(PdfBericht.richtungText(350), 'oben (350°)');
  });
}
