import 'dart:io';
import 'dart:typed_data';

import 'package:bautagebuch/data/ablage.dart';
import 'package:bautagebuch/data/models.dart';
import 'package:bautagebuch/data/projekt_store.dart';
import 'package:bautagebuch/sync/abgleich_client.dart';
import 'package:bautagebuch/sync/abgleich_server.dart';
import 'package:bautagebuch/sync/kopplung.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List jpg(int farbe) {
  final b = img.Image(width: 600, height: 400);
  img.fill(b, color: img.ColorRgb8(farbe, 100, 50));
  return Uint8List.fromList(img.encodeJpg(b));
}

void main() {
  late Directory tmp;
  late Ablage pc;
  late Ablage handy;
  late AbgleichServer server;
  late Partner partner;

  setUpAll(() {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('bautagebuch_abgleich');
    pc = Ablage(p.join(tmp.path, 'pc'));
    handy = Ablage(p.join(tmp.path, 'handy'));
    await pc.init();
    await handy.init();
    final kopplung = await PcKopplung.laden(pc.wurzel);
    server = AbgleichServer(pc, kopplung, port: 0);
    await server.starten();
    expect(server.fehler, isNull);
    partner = Partner(adressen: ['127.0.0.1'], port: server.tatsaechlicherPort, code: kopplung.code);
  });

  tearDown(() async {
    await server.stoppen();
    await tmp.delete(recursive: true);
  });

  Future<String> abgleichen() async {
    final c = AbgleichClient(handy, partner);
    try {
      return (await c.abgleichen()).text;
    } finally {
      c.schliessen();
    }
  }

  test('Projekt vom Handy kommt mit Plan, Pins und Fotos auf den PC und zurück', () async {
    // Handy: Projekt mit Plan, Pin, Foto, Schlagwort.
    final info = await handy.projektAnlegen(name: 'Baustelle A');
    var h = await handy.oeffnen(info);
    final plan = await h.geschossAnlegen('Heizung');
    await h.planSpeichern(plan.id, bytes: jpg(10), endung: 'jpg', breite: 600, hoehe: 400);
    final pin = await h.pinAnlegen(plan.id, x: 0.3, y: 0.4);
    await h.pinSchlagworte(pin.id, {Kategorie.zustand: 'Mangel'});
    await h.fotoHinzufuegen(pin.id, bytes: jpg(200), dateiname: 'a.jpg');
    await h.schliessen();
    await handy.schlagworte.hinzufuegen(Kategorie.gewerk, 'Gerüstbau');

    final text1 = await abgleichen();
    expect(text1, contains('Dateien zum PC'));

    // PC hat alles.
    final pcProjekte = await pc.projekte();
    expect(pcProjekte.single.name, 'Baustelle A');
    var s = await pc.oeffnen(pcProjekte.single);
    final pcPlan = (await s.geschosse()).single;
    expect(File(s.planPfad(pcPlan)).existsSync(), isTrue);
    final pcPin = (await s.pins(pcPlan.id)).single;
    expect(pcPin.zustand, 'Mangel');
    final pcFoto = (await s.fotos(pcPin.id)).single;
    expect(File(s.fotoPfad(pcFoto)).existsSync(), isTrue);
    expect(File(s.vorschauPfad(pcFoto)).existsSync(), isTrue);
    expect(pc.schlagworte.werte(Kategorie.gewerk), contains('Gerüstbau'));

    // Zweiter Abgleich ohne Änderungen.
    expect(await abgleichen(), startsWith('Alles war schon aktuell'));

    // PC ändert Notiz und fügt Foto hinzu, Handy löscht gleichzeitig nichts: kommt aufs Handy.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await s.pinNotiz(pcPin.id, 'Vom PC ergänzt');
    await s.fotoHinzufuegen(pcPin.id, bytes: jpg(90), dateiname: 'b.jpg');
    await s.schliessen();

    final text3 = await abgleichen();
    expect(text3, contains('vom PC'));
    h = await handy.oeffnen((await handy.projekte()).single);
    final hPin = (await h.pins(plan.id)).single;
    expect(hPin.notiz, 'Vom PC ergänzt');
    final hFotos = await h.fotos(hPin.id);
    expect(hFotos.length, 2);
    for (final f in hFotos) {
      expect(File(h.fotoPfad(f)).existsSync(), isTrue);
    }

    // Handy löscht den Pin: Löschung kommt auf den PC.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await h.pinLoeschen(hPin.id);
    await h.schliessen();
    await abgleichen();
    s = await pc.oeffnen((await pc.projekte()).single);
    expect(await s.pins(pcPlan.id), isEmpty);
    await s.schliessen();
  });

  test('Gleichzeitige Änderung: die jüngere gewinnt auf beiden Seiten', () async {
    final info = await handy.projektAnlegen(name: 'B');
    final h = await handy.oeffnen(info);
    final plan = await h.geschossAnlegen('EG');
    final pin = await h.pinAnlegen(plan.id, x: 0.5, y: 0.5);
    await h.schliessen();
    await abgleichen();

    final s = await pc.oeffnen((await pc.projekte()).single);
    await s.pinNotiz(pin.id, 'PC alt');
    await s.schliessen();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final h2 = await handy.oeffnen(info);
    await h2.pinNotiz(pin.id, 'Handy neu');
    await h2.schliessen();

    await abgleichen();
    final s2 = await pc.oeffnen((await pc.projekte()).single);
    expect((await s2.pin(pin.id))!.notiz, 'Handy neu');
    await s2.schliessen();
    final h3 = await handy.oeffnen(info);
    expect((await h3.pin(pin.id))!.notiz, 'Handy neu');
    await h3.schliessen();
  });

  test('Falscher Code wird abgelehnt', () async {
    final c = AbgleichClient(handy, Partner(adressen: ['127.0.0.1'], port: partner.port, code: 'AAAAAAAA'));
    await expectLater(c.abgleichen(), throwsA(isA<AbgleichFehler>()));
    c.schliessen();
  });

  test('QR-Code und Eingabe werden gelesen', () async {
    final k = PcKopplung('ABCDEFGH');
    final partner = Partner.ausQr(k.qrInhalt(['192.168.178.20', '10.0.0.5']))!;
    expect(partner.adressen, ['192.168.178.20', '10.0.0.5']);
    expect(partner.code, 'ABCDEFGH');
    expect(Partner.ausQr('https://example.com'), isNull);
    expect(Partner.ausEingabe('192.168.178.20', 'abcd-efgh')!.code, 'ABCDEFGH');
    expect(Partner.ausEingabe('kein host', 'ABCDEFGH'), isNull);
  });
}
