import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../data/projekt_store.dart';
import '../data/schlagworte.dart';
import '../ui/dialoge.dart';
import 'pdf_bericht.dart';

/// Verkleinert ein Bild mit dem schnellen Decoder des Systems; nur das JPEG-Kodieren läuft in Dart.
Future<Uint8List> bildVerkleinernNativ(String pfad, int maxKante) async {
  final bytes = await File(pfad).readAsBytes();
  final puffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final beschreibung = await ui.ImageDescriptor.encoded(puffer);
  final breiter = beschreibung.width >= beschreibung.height;
  final groesste = math.max(beschreibung.width, beschreibung.height);
  final ziel = math.min(groesste, maxKante);
  // Nur eine Kante vorgeben: so bleibt das Seitenverhältnis auch bei gedrehten Fotos (EXIF) erhalten.
  final codec = await beschreibung.instantiateCodec(
    targetWidth: breiter ? ziel : null,
    targetHeight: breiter ? null : ziel,
  );
  final bild = (await codec.getNextFrame()).image;
  final rgba = (await bild.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final b = bild.width;
  final h = bild.height;
  bild.dispose();
  codec.dispose();
  beschreibung.dispose();
  puffer.dispose();
  final daten = TransferableTypedData.fromList([rgba.buffer.asUint8List()]);
  return Isolate.run(() {
    final roh = daten.materialize();
    final i = img.Image.fromBytes(width: b, height: h, bytes: roh, numChannels: 4);
    return img.encodeJpg(i, quality: 82);
  });
}

/// Fragt Pläne und Optionen ab, erzeugt den PDF-Bericht und bietet Speichern bzw. Teilen an.
Future<void> berichtErstellen(BuildContext context, ProjektStore store, Schlagworte schlagworte) async {
  final plaene = await store.geschosse();
  if (!context.mounted) return;
  if (plaene.isEmpty) {
    meldung(context, 'Das Projekt hat noch keine Pläne.');
    return;
  }
  final optionen = await showDialog<BerichtOptionen>(
    context: context,
    builder: (_) => _OptionenDialog(plaene: plaene),
  );
  if (optionen == null || !context.mounted) return;

  final status = ValueNotifier<String>('Bericht wird erstellt …');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 24),
          Expanded(
            child: ValueListenableBuilder<String>(valueListenable: status, builder: (_, t, _) => Text(t)),
          ),
        ],
      ),
    ),
  );
  Uint8List pdf;
  String name;
  try {
    final bericht = PdfBericht(
      store: store,
      schlagworte: schlagworte,
      verkleinern: bildVerkleinernNativ,
      schriftNormal: (await rootBundle.load('assets/fonts/LiberationSans-Regular.ttf')).buffer.asUint8List(),
      schriftFett: (await rootBundle.load('assets/fonts/LiberationSans-Bold.ttf')).buffer.asUint8List(),
    );
    pdf = await bericht.erzeugen(optionen, fortschritt: (t) => status.value = t);
    final info = await store.info();
    final d = DateTime.now();
    final datum = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    name = '${info.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')} – Bericht $datum.pdf';
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      meldung(context, 'Bericht fehlgeschlagen: $e');
    }
    return;
  } finally {
    status.dispose();
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();

  if (Platform.isAndroid) {
    final temp = File(p.join(Directory.systemTemp.path, name));
    await temp.writeAsBytes(pdf, flush: true);
    if (!context.mounted) return;
    final wahl = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bericht fertig'),
        content: Text('${(pdf.length / 1024 / 1024).toStringAsFixed(1)} MB'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'speichern'), child: const Text('Speichern')),
          FilledButton(onPressed: () => Navigator.pop(context, 'teilen'), child: const Text('Öffnen / Teilen')),
        ],
      ),
    );
    if (wahl == 'teilen') {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(temp.path, mimeType: 'application/pdf')],
          title: name,
        ),
      );
    } else if (wahl == 'speichern') {
      final ziel = await FilePicker.saveFile(fileName: name, bytes: pdf, mimeType: 'application/pdf');
      if (ziel != null && context.mounted) meldung(context, 'Bericht gespeichert.');
    }
    return;
  }

  final ziel = await FilePicker.saveFile(
    dialogTitle: 'Bericht speichern',
    fileName: name,
    bytes: pdf,
    mimeType: 'application/pdf',
  );
  if (ziel == null) return;
  // Manche Plattformen schreiben nicht selbst: sicherstellen, dass die Datei da ist.
  final datei = File(ziel.toFilePath(windows: Platform.isWindows));
  if (!await datei.exists() || await datei.length() == 0) await datei.writeAsBytes(pdf, flush: true);
  await launchUrl(Uri.file(datei.path));
}

class _OptionenDialog extends StatefulWidget {
  const _OptionenDialog({required this.plaene});

  final List<Geschoss> plaene;

  @override
  State<_OptionenDialog> createState() => _OptionenDialogState();
}

class _OptionenDialogState extends State<_OptionenDialog> {
  late final Set<String> _gewaehlt = {for (final g in widget.plaene) g.id};
  bool _ohneFotos = true;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('PDF-Bericht'),
    content: SizedBox(
      width: 400,
      child: ListView(
        shrinkWrap: true,
        children: [
          const Text('Pläne'),
          for (final g in widget.plaene)
            CheckboxListTile(
              dense: true,
              value: _gewaehlt.contains(g.id),
              title: Text(g.name),
              onChanged: (v) => setState(() => v == true ? _gewaehlt.add(g.id) : _gewaehlt.remove(g.id)),
            ),
          const Divider(),
          SwitchListTile(
            dense: true,
            value: _ohneFotos,
            title: const Text('Pins ohne Fotos aufnehmen'),
            onChanged: (v) => setState(() => _ohneFotos = v),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
      FilledButton(
        onPressed: _gewaehlt.isEmpty
            ? null
            : () => Navigator.pop(
                context,
                BerichtOptionen(
                  planIds: [
                    for (final g in widget.plaene)
                      if (_gewaehlt.contains(g.id)) g.id,
                  ],
                  pinsOhneFotos: _ohneFotos,
                ),
              ),
        child: const Text('Erstellen'),
      ),
    ],
  );
}
