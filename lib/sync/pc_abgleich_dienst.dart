import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/ablage.dart';
import 'foto_export.dart';
import 'ordner_abgleich.dart';

/// Stand des letzten Laufs für die Anzeige.
class DienstStatus {
  const DienstStatus({this.laeuft = false, this.text = '', this.zeit, this.fehler = false});

  final bool laeuft;
  final String text;
  final DateTime? zeit;
  final bool fehler;
}

/// Steuert am PC den Abgleich über den Abgleichordner und den Foto-Export:
/// beim Start, nach jedem WLAN-Abgleich, alle 5 Minuten, beim Beenden und auf Knopfdruck.
class PcAbgleichDienst {
  PcAbgleichDienst(this.ablage);

  /// Der laufende Dienst (nur am PC), damit die Einstellungen ihn erreichen.
  static PcAbgleichDienst? instanz;

  final Ablage ablage;
  final status = ValueNotifier<DienstStatus>(const DienstStatus());
  Timer? _timer;
  Future<void>? _laufend;
  bool _nochmal = false;

  bool get aktiv =>
      ablage.einstellungen.abgleichOrdner.value != null || ablage.einstellungen.exportOrdner.value != null;

  void starten() {
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => jetzt());
    jetzt();
  }

  void beenden() => _timer?.cancel();

  /// Startet einen Lauf. Läuft schon einer, folgt direkt danach ein weiterer.
  Future<void> jetzt() {
    if (!aktiv) return Future.value();
    if (_laufend != null) {
      _nochmal = true;
      return _laufend!;
    }
    return _laufend = _lauf().whenComplete(() {
      _laufend = null;
      if (_nochmal) {
        _nochmal = false;
        jetzt();
      }
    });
  }

  Future<void> _lauf() async {
    final e = ablage.einstellungen;
    final teile = <String>[];
    var fehler = false;
    void melde(String t) => status.value = DienstStatus(laeuft: true, text: t, zeit: status.value.zeit);

    final abgleich = e.abgleichOrdner.value;
    if (abgleich != null) {
      try {
        if (!await Directory(abgleich).exists()) throw FileSystemException('Ordner nicht gefunden', abgleich);
        final bericht = await OrdnerAbgleich(ablage, abgleich).abgleichen(fortschritt: melde);
        teile.add('Abgleich: ${bericht.text}');
      } catch (err) {
        fehler = true;
        teile.add('Abgleich fehlgeschlagen: $err');
      }
    }
    final export = e.exportOrdner.value;
    if (export != null) {
      try {
        if (!await Directory(export).exists()) throw FileSystemException('Ordner nicht gefunden', export);
        final n = await FotoExport(ablage, export).exportieren(fortschritt: melde);
        teile.add(n == 0 ? 'Foto-Export: aktuell.' : 'Foto-Export: $n Dateien aktualisiert.');
      } catch (err) {
        fehler = true;
        teile.add('Foto-Export fehlgeschlagen: $err');
      }
    }
    status.value = DienstStatus(text: teile.join('\n'), zeit: DateTime.now(), fehler: fehler);
  }
}
