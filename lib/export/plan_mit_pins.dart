import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Ein Pin, wie er ins Planbild gezeichnet wird.
class PlanPin {
  const PlanPin({required this.nummer, required this.x, required this.y, this.richtung, required this.farbe});

  final int nummer;

  /// 0 = links/oben, 1 = rechts/unten.
  final double x;
  final double y;

  /// Blickrichtung in Grad, 0 = oben, im Uhrzeigersinn.
  final double? richtung;

  /// ARGB.
  final int farbe;

  /// Für die Erkennung, ob das Bild neu gezeichnet werden muss.
  String get signatur => '$nummer:${x.toStringAsFixed(5)}:${y.toStringAsFixed(5)}:${richtung?.round()}:$farbe';
}

/// Zeichnet nummerierte Pins (Kreis, Nummer, Blickrichtung) in einen Plan
/// und gibt ein JPG zurück. Läuft in einem eigenen Isolate.
Future<Uint8List> planMitPinsZeichnen(Uint8List planBytes, List<PlanPin> pins) =>
    Isolate.run(() => planMitPinsJpg(planBytes, pins));

Uint8List planMitPinsJpg(Uint8List planBytes, List<PlanPin> pins) {
  final geladen = img.decodeImage(planBytes);
  if (geladen == null) throw const FormatException('Der Plan konnte nicht gelesen werden.');
  // Immer 3 Kanäle mit 8 Bit, damit halbtransparentes Zeichnen überall gleich aussieht.
  var bild = img.bakeOrientation(geladen).convert(format: img.Format.uint8, numChannels: 3);
  // Kleine Pläne vergrößern, damit Nummern lesbar bleiben.
  final laengste = math.max(bild.width, bild.height);
  if (laengste < 1600) {
    final f = 1600 / laengste;
    bild = img.copyResize(bild, width: (bild.width * f).round(), height: (bild.height * f).round());
  }
  final w = bild.width, h = bild.height;
  final r = math.max(18, (math.max(w, h) / 110).round());

  // Erst alle Blickrichtungen, damit kein Kegel eine Nummer überdeckt.
  for (final pin in pins) {
    final richtung = pin.richtung;
    if (richtung == null) continue;
    final cx = pin.x * w, cy = pin.y * h;
    final laenge = r * 3.4;
    final punkte = [img.Point(cx, cy)];
    for (var g = -30.0; g <= 30.0; g += 5) {
      final rad = (richtung + g) * math.pi / 180;
      punkte.add(img.Point(cx + laenge * math.sin(rad), cy - laenge * math.cos(rad)));
    }
    img.fillPolygon(bild, vertices: punkte, color: _farbe(pin.farbe, 110));
  }

  for (final pin in pins) {
    final cx = (pin.x * w).round(), cy = (pin.y * h).round();
    final text = '${pin.nummer}';
    // Dreistellige Nummern bekommen einen etwas größeren Kreis.
    final radius = text.length > 2 ? (r * 1.25).round() : r;
    img.fillCircle(
      bild,
      x: cx,
      y: cy,
      radius: radius + math.max(2, r ~/ 8),
      color: img.ColorRgb8(255, 255, 255),
      antialias: true,
    );
    img.fillCircle(bild, x: cx, y: cy, radius: radius, color: _farbe(pin.farbe, 255), antialias: true);
    final schrift = _schrift(text, radius * 2 * 0.9);
    final breite = _textBreite(schrift, text);
    img.drawString(
      bild,
      text,
      font: schrift,
      x: cx - breite ~/ 2,
      y: cy - schrift.lineHeight ~/ 2,
      color: img.ColorRgb8(255, 255, 255),
    );
  }
  return Uint8List.fromList(img.encodeJpg(bild, quality: 88));
}

img.Color _farbe(int argb, int alpha) => img.ColorRgba8((argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF, alpha);

/// Größte eingebaute Schrift, deren Text in [maxBreite] passt.
img.BitmapFont _schrift(String text, double maxBreite) {
  for (final s in [img.arial48, img.arial24]) {
    if (_textBreite(s, text) <= maxBreite) return s;
  }
  return img.arial14;
}

int _textBreite(img.BitmapFont s, String text) {
  var b = 0;
  for (final c in text.codeUnits) {
    b += s.characters[c]?.xAdvance ?? s.base ~/ 2;
  }
  return b;
}
