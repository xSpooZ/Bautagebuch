import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Geräteeigene Einstellungen (werden nicht abgeglichen), gespeichert in `einstellungen.json`.
class Einstellungen {
  Einstellungen(String wurzel) : _datei = File(p.join(wurzel, 'einstellungen.json'));

  final File _datei;

  /// Hell, Dunkel oder wie das System.
  final design = ValueNotifier<ThemeMode>(ThemeMode.system);

  /// PC: gemeinsamer Ordner (z. B. in Google Drive) für den Abgleich mehrerer PCs.
  final abgleichOrdner = ValueNotifier<String?>(null);

  /// PC: Ordner für die lesbare Kopie aller Fotos.
  final exportOrdner = ValueNotifier<String?>(null);

  Future<void> laden() async {
    try {
      if (!await _datei.exists()) return;
      final json = jsonDecode(await _datei.readAsString()) as Map<String, dynamic>;
      design.value = ThemeMode.values.firstWhere((m) => m.name == json['design'], orElse: () => ThemeMode.system);
      abgleichOrdner.value = json['abgleichOrdner'] as String?;
      exportOrdner.value = json['exportOrdner'] as String?;
    } catch (_) {
      // Kaputte Datei: Standardwerte behalten.
    }
  }

  Future<void> designSetzen(ThemeMode modus) async {
    design.value = modus;
    await _speichern();
  }

  Future<void> abgleichOrdnerSetzen(String? ordner) async {
    abgleichOrdner.value = ordner;
    await _speichern();
  }

  Future<void> exportOrdnerSetzen(String? ordner) async {
    exportOrdner.value = ordner;
    await _speichern();
  }

  Future<void> _speichern() async {
    await _datei.parent.create(recursive: true);
    await _datei.writeAsString(
      jsonEncode({
        'design': design.value.name,
        'abgleichOrdner': abgleichOrdner.value,
        'exportOrdner': exportOrdner.value,
      }),
    );
  }
}
