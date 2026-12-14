import 'dart:io';

import 'package:bautagebuch/update/windows_update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('Pfade mit Apostroph werden im Skript korrekt maskiert', () {
    final s = WindowsUpdate.skript(
      prozessId: 1234,
      zip: r"C:\Users\Jürgen's PC\Temp\a.zip",
      programmOrdner: r'C:\Programme\Bautagebuch',
      exe: r'C:\Programme\Bautagebuch\bautagebuch.exe',
      protokoll: r'C:\Temp\log.txt',
    );
    expect(s, contains(r"$zip = 'C:\Users\Jürgen''s PC\Temp\a.zip'"));
    expect(s, contains('Wait-Process -Id 1234'));
    expect(s, contains(r"Start-Process -FilePath $exe"));
    expect(s, isNot(contains(r'\$')));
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
