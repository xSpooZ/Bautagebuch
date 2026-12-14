import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/projekt_store.dart';
import 'dialoge.dart';

/// Eine ausgewählte Bilddatei, egal ob Kamera, Galerie oder Drag & Drop.
class BildQuelle {
  BildQuelle({required this.name, required this.lesen, this.geaendertAm});

  final String name;
  final Future<Uint8List> Function() lesen;
  final DateTime? geaendertAm;

  static Future<BildQuelle> ausXFile(XFile f) async {
    DateTime? geaendert;
    try {
      geaendert = await f.lastModified();
    } catch (_) {}
    return BildQuelle(name: f.name, lesen: f.readAsBytes, geaendertAm: geaendert);
  }
}

final _picker = ImagePicker();

/// Kamera gibt es nur auf dem Handy.
bool get kameraVerfuegbar => kameraErzwingen ?? Platform.isAndroid;

/// Nur für Tests: Kamera-Eintrag erzwingen.
@visibleForTesting
bool? kameraErzwingen;

Future<List<BildQuelle>> fotoAufnehmen() async {
  final f = await _picker.pickImage(source: ImageSource.camera);
  return f == null ? [] : [await BildQuelle.ausXFile(f)];
}

Future<List<BildQuelle>> fotosAuswaehlen() async {
  final dateien = await _picker.pickMultiImage();
  return [for (final f in dateien) await BildQuelle.ausXFile(f)];
}

/// Speichert die Bilder zum Pin und zeigt dabei einen Fortschritt an.
/// Gibt die Anzahl erfolgreich gespeicherter Fotos zurück.
Future<int> fotosSpeichern(BuildContext context, ProjektStore store, String pinId, List<BildQuelle> quellen) async {
  if (quellen.isEmpty) return 0;
  final status = ValueNotifier<String>('Foto 1 von ${quellen.length} wird gespeichert …');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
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
    ),
  );
  var ok = 0;
  final fehler = <String>[];
  for (var i = 0; i < quellen.length; i++) {
    status.value = 'Foto ${i + 1} von ${quellen.length} wird gespeichert …';
    final q = quellen[i];
    try {
      await store.fotoHinzufuegen(pinId, bytes: await q.lesen(), dateiname: q.name, ersatzDatum: q.geaendertAm);
      ok++;
    } catch (e) {
      fehler.add(q.name);
    }
  }
  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
    if (fehler.isNotEmpty) meldung(context, 'Nicht lesbar und übersprungen: ${fehler.join(', ')}');
  }
  status.dispose();
  return ok;
}
