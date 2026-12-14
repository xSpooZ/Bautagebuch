import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dialoge.dart';

/// Ersetzt Zeichen, die in Windows-Dateinamen nicht erlaubt sind.
String sichererDateiname(String s) => s.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_').trim();

String heuteText() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Gibt eine erzeugte Datei aus: am PC speichern und öffnen, am Handy teilen/öffnen oder speichern.
Future<void> dateiAusgeben(BuildContext context, Uint8List bytes, String name, String mime) async {
  if (Platform.isAndroid) {
    final temp = File(p.join(Directory.systemTemp.path, name));
    await temp.writeAsBytes(bytes, flush: true);
    if (!context.mounted) return;
    final wahl = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Datei fertig'),
        content: Text('$name\n${(bytes.length / 1024 / 1024).toStringAsFixed(1)} MB'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'speichern'), child: const Text('Speichern')),
          FilledButton(onPressed: () => Navigator.pop(context, 'teilen'), child: const Text('Öffnen / Teilen')),
        ],
      ),
    );
    if (wahl == 'teilen') {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(temp.path, mimeType: mime)],
          title: name,
        ),
      );
    } else if (wahl == 'speichern') {
      final ziel = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mime);
      if (ziel != null && context.mounted) meldung(context, 'Gespeichert.');
    }
    return;
  }

  final ziel = await FilePicker.saveFile(dialogTitle: 'Speichern unter', fileName: name, bytes: bytes, mimeType: mime);
  if (ziel == null) return;
  // Sicherstellen, dass die Datei geschrieben ist, dann mit dem Standardprogramm öffnen.
  final datei = File(ziel.toFilePath(windows: Platform.isWindows));
  if (!await datei.exists() || await datei.length() == 0) await datei.writeAsBytes(bytes, flush: true);
  await launchUrl(Uri.file(datei.path));
}
