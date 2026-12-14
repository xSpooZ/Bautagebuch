import 'dart:isolate';
import 'dart:typed_data';

import 'package:exif/exif.dart';
import 'package:image/image.dart' as img;

/// Ergebnis der Fotoverarbeitung.
class VerarbeitetesFoto {
  VerarbeitetesFoto({required this.vorschauJpg, this.aufgenommenAm});

  final Uint8List vorschauJpg;

  /// Aufnahmezeitpunkt aus den EXIF-Daten, falls vorhanden.
  final DateTime? aufgenommenAm;
}

class FotoVerarbeitung {
  static const vorschauBreite = 480;

  /// Erstellt die Vorschau und liest das Aufnahmedatum. Läuft in einem eigenen Isolate,
  /// damit die Oberfläche nicht ruckelt.
  static Future<VerarbeitetesFoto> verarbeiten(Uint8List bytes) => Isolate.run(() => _verarbeiten(bytes));

  static Future<VerarbeitetesFoto> _verarbeiten(Uint8List bytes) async {
    final original = img.decodeImage(bytes);
    if (original == null) throw const FormatException('Das Bild konnte nicht gelesen werden.');
    final gedreht = img.bakeOrientation(original);
    final klein = gedreht.width > vorschauBreite ? img.copyResize(gedreht, width: vorschauBreite) : gedreht;
    final vorschau = Uint8List.fromList(img.encodeJpg(klein, quality: 80));
    return VerarbeitetesFoto(vorschauJpg: vorschau, aufgenommenAm: await exifDatum(bytes));
  }

  /// Liest `DateTimeOriginal` (Format `2026:12:14 15:04:10`), sonst null.
  static Future<DateTime?> exifDatum(Uint8List bytes) async {
    try {
      final tags = await readExifFromBytes(bytes);
      final wert = (tags['EXIF DateTimeOriginal'] ?? tags['Image DateTime'])?.printable;
      if (wert == null) return null;
      final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})').firstMatch(wert.trim());
      if (m == null) return null;
      final t = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
      return DateTime(t[0], t[1], t[2], t[3], t[4], t[5]);
    } catch (_) {
      return null;
    }
  }
}
