import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Zeichnet einen Pin: Kreis mit Nummer und, falls gesetzt, einen Blickrichtungs-Kegel.
class PinMarker extends StatelessWidget {
  const PinMarker({
    super.key,
    required this.nummer,
    this.richtung,
    this.farbe,
    this.markiert = false,
    this.fotoAnzahl = 0,
    this.offeneMaengel = 0,
  });

  /// Gesamtgröße des Markers (inkl. Kegel) in logischen Pixeln.
  static const groesse = 72.0;
  static const kreis = 26.0;

  final int nummer;
  final double? richtung;
  final Color? farbe;
  final bool markiert;
  final int fotoAnzahl;

  /// Offene Mängel/Aufgaben: kleines rotes Abzeichen.
  final int offeneMaengel;

  @override
  Widget build(BuildContext context) {
    final f = farbe ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: groesse,
      height: groesse,
      child: CustomPaint(
        painter: _KegelPainter(richtung: richtung, farbe: f),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: kreis,
              height: kreis,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fotoAnzahl == 0 ? Colors.white : f,
                shape: BoxShape.circle,
                border: Border.all(color: markiert ? Colors.orange : f, width: markiert ? 4 : 2.5),
                boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black38)],
              ),
              child: Text(
                '$nummer',
                style: TextStyle(
                  fontSize: nummer > 99 ? 10 : 12,
                  fontWeight: FontWeight.bold,
                  color: fotoAnzahl == 0 ? f : Colors.white,
                ),
              ),
            ),
            if (offeneMaengel > 0)
              Positioned(
                left: groesse / 2 + kreis / 2 - 9,
                top: groesse / 2 - kreis / 2 - 7,
                child: Container(
                  width: 16,
                  height: 16,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.red.shade700,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: const Text(
                    '!',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _KegelPainter extends CustomPainter {
  _KegelPainter({required this.richtung, required this.farbe});

  final double? richtung;
  final Color farbe;

  @override
  void paint(Canvas canvas, Size size) {
    final r = richtung;
    if (r == null) return;
    final mitte = size.center(Offset.zero);
    final radius = size.width / 2;
    // 0° = oben, im Uhrzeigersinn. Flutter: 0 rad = rechts.
    final start = (r - 90 - 30) * math.pi / 180;
    final pfad = Path()
      ..moveTo(mitte.dx, mitte.dy)
      ..arcTo(Rect.fromCircle(center: mitte, radius: radius), start, 60 * math.pi / 180, false)
      ..close();
    canvas.drawPath(pfad, Paint()..color = farbe.withValues(alpha: 0.35));
    canvas.drawPath(
      pfad,
      Paint()
        ..color = farbe
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_KegelPainter alt) => alt.richtung != richtung || alt.farbe != farbe;
}
