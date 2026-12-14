import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

/// Ein für die App aufbereiteter Grundriss.
class PlanBild {
  PlanBild({required this.bytes, required this.endung, required this.breite, required this.hoehe});

  final Uint8List bytes;
  final String endung;
  final int breite;
  final int hoehe;
}

/// Wandelt importierte Dateien (Bild oder PDF) in ein Planbild um.
class PlanImport {
  /// Längste Seite eines aus PDF gerenderten Plans in Pixeln.
  /// 4000 px reichen für scharfes Zoomen, ohne ältere Handys zu überlasten.
  static const pdfMaxPixel = 4000;

  static const bildEndungen = ['jpg', 'jpeg', 'png'];
  static const alleEndungen = [...bildEndungen, 'pdf'];

  static bool istPdf(String dateiname) => dateiname.toLowerCase().endsWith('.pdf');

  /// Liest Breite und Höhe eines JPG/PNG.
  static Future<PlanBild> ausBild(Uint8List bytes, String dateiname) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final beschreibung = await ui.ImageDescriptor.encoded(buffer);
    final bild = PlanBild(
      bytes: bytes,
      endung: dateiname.toLowerCase().endsWith('.png') ? 'png' : 'jpg',
      breite: beschreibung.width,
      hoehe: beschreibung.height,
    );
    beschreibung.dispose();
    buffer.dispose();
    return bild;
  }

  /// Anzahl der Seiten einer PDF-Datei.
  static Future<int> pdfSeitenzahl(Uint8List bytes) async {
    final doc = await PdfDocument.openData(bytes);
    try {
      return doc.pages.length;
    } finally {
      await doc.dispose();
    }
  }

  /// Rendert eine PDF-Seite (1-basiert) als PNG.
  static Future<PlanBild> ausPdf(Uint8List bytes, {int seite = 1}) async {
    final doc = await PdfDocument.openData(bytes);
    try {
      final page = doc.pages[seite - 1];
      final laengste = page.width > page.height ? page.width : page.height;
      final faktor = pdfMaxPixel / laengste;
      final breite = (page.width * faktor).round();
      final hoehe = (page.height * faktor).round();
      final pdfBild = await page.render(
        fullWidth: breite.toDouble(),
        fullHeight: hoehe.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (pdfBild == null) {
        throw StateError('Die PDF-Seite konnte nicht gerendert werden.');
      }
      final ui.Image bild;
      try {
        bild = await pdfBild.createImage();
      } finally {
        pdfBild.dispose();
      }
      try {
        final png = await bild.toByteData(format: ui.ImageByteFormat.png);
        return PlanBild(
          bytes: png!.buffer.asUint8List(),
          endung: 'png',
          breite: bild.width,
          hoehe: bild.height,
        );
      } finally {
        bild.dispose();
      }
    } finally {
      await doc.dispose();
    }
  }
}
