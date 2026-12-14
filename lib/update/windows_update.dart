import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Automatisches Update unter Windows.
///
/// Ablauf: ZIP herunterladen und in einen Arbeitsordner entpacken. Dann die
/// neue Version von dort mit [schalter] starten und die alte beenden. Die neue
/// Version kopiert sich über den Programmordner und startet ihn neu. Die Projekte liegen in „Dokumente\Bautagebuch“ und werden
/// dabei nicht angefasst.
class WindowsUpdate {
  /// Ordner, in dem die laufende bautagebuch.exe liegt.
  static Directory get programmOrdner => File(Platform.resolvedExecutable).parent;

  /// Prüft, ob in den Programmordner geschrieben werden darf.
  static Future<bool> ordnerBeschreibbar(Directory ordner) async {
    final probe = File(p.join(ordner.path, '.update-probe-${DateTime.now().microsecondsSinceEpoch}'));
    try {
      await probe.writeAsString('ok');
      await probe.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Lädt [url] nach [ziel] und meldet den Fortschritt in Prozent (oder -1, wenn unbekannt).
  static Future<void> herunterladen(
    String url,
    File ziel, {
    required void Function(int prozent) fortschritt,
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    final teil = File('${ziel.path}.teil');
    try {
      final antwort = await c.send(http.Request('GET', Uri.parse(url)));
      if (antwort.statusCode != 200) {
        throw HttpException('Server antwortet mit ${antwort.statusCode}');
      }
      final gesamt = antwort.contentLength ?? 0;
      var geladen = 0;
      var letzte = -2;
      final sink = teil.openWrite();
      try {
        await for (final stueck in antwort.stream) {
          sink.add(stueck);
          geladen += stueck.length;
          final prozent = gesamt > 0 ? (geladen * 100 ~/ gesamt) : -1;
          if (prozent != letzte) {
            letzte = prozent;
            fortschritt(prozent);
          }
        }
      } finally {
        await sink.close();
      }
      if (gesamt > 0 && geladen != gesamt) {
        throw const HttpException('Download unvollständig');
      }
      if (await ziel.exists()) await ziel.delete();
      await teil.rename(ziel.path);
    } catch (_) {
      if (await teil.exists()) await teil.delete();
      rethrow;
    } finally {
      if (client == null) c.close();
    }
  }

  /// Kommandozeilen-Schalter, mit dem die neue Version sich selbst einspielt.
  static const schalter = '--update-installieren';

  /// Arbeitsordner für Download und entpackte neue Version.
  static Future<Directory> arbeitsOrdner() async {
    final d = Directory(p.join(Directory.systemTemp.path, 'bautagebuch-update'));
    await d.create(recursive: true);
    return d;
  }

  static Directory neuOrdner(Directory arbeit) => Directory(p.join(arbeit.path, 'neu'));

  /// Protokolldatei eines fehlgeschlagenen Updates.
  static File protokollDatei(Directory arbeit) => File(p.join(arbeit.path, 'update-fehler.txt'));

  /// Entpackt [zip] nach [ziel] (vorher geleert).
  static Future<void> entpacken(File zip, Directory ziel) async {
    if (await ziel.exists()) await ziel.delete(recursive: true);
    await ziel.create(recursive: true);
    await extractFileToDisk(zip.path, ziel.path);
  }

  /// Schritt 1 (alte Version): neue Version entpacken, deren Programm mit dem
  /// Update-Schalter starten und sich selbst beenden.
  static Future<void> einspielenUndNeustarten(File zip, Directory arbeit) async {
    final neu = neuOrdner(arbeit);
    await entpacken(zip, neu);
    final exe = File(p.join(neu.path, p.basename(Platform.resolvedExecutable)));
    if (!await exe.exists()) {
      throw const FileSystemException('Im Download fehlt das Programm');
    }
    await Process.start(
      exe.path,
      [schalter, programmOrdner.path, '$pid'],
      workingDirectory: neu.path,
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  /// Schritt 2 (neue Version aus dem Arbeitsordner): wartet, bis die alte
  /// Version beendet ist, kopiert sich über den Programmordner und startet ihn.
  static Future<void> installieren(List<String> args, {void Function(String)? status}) async {
    final ziel = Directory(args[args.indexOf(schalter) + 1]);
    final quelle = File(Platform.resolvedExecutable).parent;
    final arbeit = await arbeitsOrdner();
    try {
      status?.call('Warte, bis die alte Version beendet ist …');
      await ordnerKopieren(quelle, ziel, status: status);
      final protokoll = protokollDatei(arbeit);
      if (await protokoll.exists()) await protokoll.delete();
    } catch (e) {
      await protokollDatei(arbeit).writeAsString('${DateTime.now().toIso8601String()} $e');
    }
    await Process.start(
      p.join(ziel.path, p.basename(Platform.resolvedExecutable)),
      [],
      workingDirectory: ziel.path,
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  /// Kopiert alle Dateien aus [quelle] nach [ziel]. Gesperrte Dateien (altes
  /// Programm läuft noch) werden bis zu [maxWarten] lang erneut versucht.
  static Future<void> ordnerKopieren(
    Directory quelle,
    Directory ziel, {
    Duration maxWarten = const Duration(seconds: 60),
    void Function(String)? status,
  }) async {
    final dateien = await quelle.list(recursive: true).where((e) => e is File).cast<File>().toList();
    final ende = DateTime.now().add(maxWarten);
    var i = 0;
    for (final datei in dateien) {
      i++;
      final rel = p.relative(datei.path, from: quelle.path);
      final zielDatei = File(p.join(ziel.path, rel));
      await zielDatei.parent.create(recursive: true);
      while (true) {
        try {
          await datei.copy(zielDatei.path);
          break;
        } on FileSystemException {
          if (DateTime.now().isAfter(ende)) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      status?.call('Installiere … ${i * 100 ~/ dateien.length} %');
    }
  }

  /// Räumt nach einem Update auf und gibt eine Fehlermeldung zurück, falls es scheiterte.
  static Future<String?> aufraeumen() async {
    final arbeit = await arbeitsOrdner();
    String? fehler;
    final protokoll = protokollDatei(arbeit);
    if (await protokoll.exists()) {
      fehler = (await protokoll.readAsString()).trim();
      await protokoll.delete();
    }
    try {
      final neu = neuOrdner(arbeit);
      if (await neu.exists()) await neu.delete(recursive: true);
      for (final f in ['Bautagebuch-Windows.zip', 'update.ps1']) {
        final d = File(p.join(arbeit.path, f));
        if (await d.exists()) await d.delete();
      }
    } catch (_) {
      // Noch gesperrt, nächstes Mal.
    }
    return fehler;
  }
}
