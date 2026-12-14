import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'pin_marker.dart';

/// Kreis, auf dem man die Blickrichtung durch Antippen oder Ziehen festlegt.
/// 0° = nach oben auf dem Grundriss, im Uhrzeigersinn.
class RichtungWaehler extends StatelessWidget {
  const RichtungWaehler({super.key, required this.richtung, required this.geaendert, this.nummer = 0});

  final double? richtung;
  final ValueChanged<double> geaendert;
  final int nummer;

  static const _groesse = 180.0;

  void _setzen(Offset pos) {
    final d = pos - const Offset(_groesse / 2, _groesse / 2);
    if (d.distance < 8) return;
    var grad = math.atan2(d.dx, -d.dy) * 180 / math.pi;
    if (grad < 0) grad += 360;
    // Auf 5° runden, damit es ruhig bleibt.
    geaendert((grad / 5).round() * 5 % 360);
  }

  @override
  Widget build(BuildContext context) {
    final farbe = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTapDown: (d) => _setzen(d.localPosition),
      onPanStart: (d) => _setzen(d.localPosition),
      onPanUpdate: (d) => _setzen(d.localPosition),
      child: Container(
        width: _groesse,
        height: _groesse,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: farbe.withValues(alpha: 0.06),
          border: Border.all(color: farbe.withValues(alpha: 0.4)),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Positioned(top: 6, child: Text('oben', style: TextStyle(fontSize: 11))),
            Transform.scale(
              scale: _groesse / PinMarker.groesse * 0.9,
              child: PinMarker(nummer: nummer, richtung: richtung, fotoAnzahl: 1),
            ),
          ],
        ),
      ),
    );
  }
}
