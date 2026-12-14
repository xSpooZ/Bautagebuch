import 'dart:io';

import 'package:archive/archive.dart';
import 'package:bautagebuch/update/windows_update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('Neue Version wird entpackt und über den Programmordner kopiert', () async {
    final tmp = await Directory.systemTemp.createTemp('upd');
    // ZIP wie aus dem Build: flach, mit Unterordner data/.
    final archiv = Archive()
      ..add(ArchiveFile.string('bautagebuch.exe', 'neu-exe'))
      ..add(ArchiveFile.string('data/app.so', 'neu-data'));
    final zip = File('${tmp.path}/a.zip')..writeAsBytesSync(ZipEncoder().encode(archiv));

    final programm = Directory('${tmp.path}/programm')..createSync();
    File('${programm.path}/bautagebuch.exe').writeAsStringSync('alt-exe');
    File('${programm.path}/eigene.txt').writeAsStringSync('bleibt');

    final neu = Directory('${tmp.path}/neu');
    await WindowsUpdate.entpacken(zip, neu);
    await WindowsUpdate.ordnerKopieren(neu, programm);

    expect(File('${programm.path}/bautagebuch.exe').readAsStringSync(), 'neu-exe');
    expect(File('${programm.path}/data/app.so').readAsStringSync(), 'neu-data');
    expect(File('${programm.path}/eigene.txt').readAsStringSync(), 'bleibt');
    await tmp.delete(recursive: true);
  });

  test('Download schreibt Datei und meldet Fortschritt', () async {
    final tmp = await Directory.systemTemp.createTemp('upd');
    final ziel = File('${tmp.path}/x.zip');
    final daten = List<int>.generate(10000, (i) => i % 256);
    final client = MockClient.streaming(
      (req, _) async => http.StreamedResponse(
        Stream.fromIterable([daten.sublist(0, 5000), daten.sublist(5000)]),
        200,
        contentLength: daten.length,
      ),
    );
    final werte = <int>[];
    await WindowsUpdate.herunterladen('https://x/y.zip', ziel, fortschritt: werte.add, client: client);
    expect(await ziel.readAsBytes(), daten);
    expect(werte, [50, 100]);
    expect(await File('${ziel.path}.teil').exists(), isFalse);
    await tmp.delete(recursive: true);
  });

  test('Fehlerhafter Download hinterlässt keine Datei', () async {
    final tmp = await Directory.systemTemp.createTemp('upd');
    final ziel = File('${tmp.path}/x.zip');
    final client = MockClient((req) async => http.Response('nein', 404));
    await expectLater(
      WindowsUpdate.herunterladen('https://x/y.zip', ziel, fortschritt: (_) {}, client: client),
      throwsA(isA<HttpException>()),
    );
    expect(await ziel.exists(), isFalse);
    expect(await File('${ziel.path}.teil').exists(), isFalse);
    await tmp.delete(recursive: true);
  });
}
