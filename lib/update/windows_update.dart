import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Automatisches Update unter Windows.
///
/// Ablauf: ZIP herunterladen, ein kleines PowerShell-Skript schreiben und
/// starten, dann das Programm beenden. Das Skript wartet, bis das Programm
/// geschlossen ist, entpackt die neue Version über den Programmordner und
/// startet sie neu. Die Projekte liegen in „Dokumente\Bautagebuch“ und werden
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

  /// Setzt einen Text als PowerShell-Zeichenkette in einfache Anführungszeichen.
  static String psText(String s) => "'${s.replaceAll("'", "''")}'";

  /// Erzeugt das Skript, das nach dem Beenden die neue Version einspielt.
  static String skript({
    required int prozessId,
    required String zip,
    required String programmOrdner,
    required String exe,
    required String protokoll,
  }) =>
      '''
\$ErrorActionPreference = 'Stop'
\$zip = ${psText(zip)}
\$ziel = ${psText(programmOrdner)}
\$exe = ${psText(exe)}
\$log = ${psText(protokoll)}
try {
  Wait-Process -Id $prozessId -Timeout 60 -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 800
  \$tmp = Join-Path \$env:TEMP ('bautagebuch-update-' + [guid]::NewGuid().ToString())
  Expand-Archive -LiteralPath \$zip -DestinationPath \$tmp -Force
  \$versuch = 0
  while (\$true) {
    try {
      Copy-Item -Path (Join-Path \$tmp '*') -Destination \$ziel -Recurse -Force
      break
    } catch {
      \$versuch++
      if (\$versuch -ge 10) { throw }
      Start-Sleep -Seconds 1
    }
  }
  Remove-Item -LiteralPath \$tmp -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath \$zip -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath \$log -Force -ErrorAction SilentlyContinue
} catch {
  "\$(Get-Date -Format s) Update fehlgeschlagen: \$_" | Out-File -LiteralPath \$log -Encoding utf8
}
Start-Process -FilePath \$exe
''';

  /// Protokolldatei eines fehlgeschlagenen Updates (liegt neben dem Download).
  static File protokollDatei(Directory arbeitsOrdner) => File(p.join(arbeitsOrdner.path, 'update-fehler.txt'));

  /// Arbeitsordner für Download und Skript.
  static Future<Directory> arbeitsOrdner() async {
    final d = Directory(p.join(Directory.systemTemp.path, 'bautagebuch-update'));
    await d.create(recursive: true);
    return d;
  }

  /// Schreibt das Skript, startet es losgelöst und beendet das Programm.
  static Future<void> einspielenUndNeustarten(File zip, Directory arbeit) async {
    final ordner = programmOrdner;
    final skriptDatei = File(p.join(arbeit.path, 'update.ps1'));
    final text = skript(
      prozessId: pid,
      zip: zip.path,
      programmOrdner: ordner.path,
      exe: Platform.resolvedExecutable,
      protokoll: protokollDatei(arbeit).path,
    );
    // Mit BOM, damit Windows PowerShell Umlaute in Pfaden richtig liest.
    await skriptDatei.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
    await Process.start('powershell.exe', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      skriptDatei.path,
    ], mode: ProcessStartMode.detached);
    exit(0);
  }
}
