import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/dialoge.dart';
import 'update_pruefer.dart';

/// Sucht nach einem Update und bietet es an.
/// [still]: Bei „kein Update“ oder Netzwerkfehler nichts anzeigen (automatische Prüfung beim Start).
Future<void> nachUpdateSuchen(BuildContext context, {bool still = false}) async {
  VerfuegbaresUpdate? update;
  try {
    update = await UpdatePruefer.pruefen();
  } catch (e) {
    if (!still && context.mounted) meldung(context, 'Update-Prüfung fehlgeschlagen. Bist du online?');
    return;
  }
  if (!context.mounted) return;
  if (update == null) {
    if (!still) {
      final eigene = await UpdatePruefer.eigeneBuildNummer();
      if (context.mounted) meldung(context, 'Du hast die neueste Version (Build $eigene).');
    }
    return;
  }

  final installieren = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Neue Version verfügbar'),
      content: Text(
        Platform.isAndroid
            ? 'Build ${update!.build} ist verfügbar. Jetzt herunterladen und installieren? Deine Projekte bleiben erhalten.'
            : 'Build ${update!.build} ist verfügbar. Die Download-Seite wird im Browser geöffnet. '
                'Programm schließen, ZIP entpacken und den alten Ordner ersetzen. Deine Projekte bleiben erhalten.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Später')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Aktualisieren')),
      ],
    ),
  );
  if (installieren != true || !context.mounted) return;

  if (Platform.isAndroid) {
    await _androidInstallieren(context, update);
  } else {
    await launchUrl(Uri.parse(update.zipUrl), mode: LaunchMode.externalApplication);
  }
}

Future<void> _androidInstallieren(BuildContext context, VerfuegbaresUpdate update) async {
  final fortschritt = ValueNotifier<String>('Download startet …');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 24),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: fortschritt,
              builder: (_, text, _) => Text(text),
            ),
          ),
        ],
      ),
    ),
  );

  void schliessen() {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  try {
    await for (final event in OtaUpdate().execute(update.apkUrl, destinationFilename: 'Bautagebuch.apk')) {
      switch (event.status) {
        case OtaStatus.DOWNLOADING:
          fortschritt.value = 'Download: ${event.value ?? 0} %';
        case OtaStatus.INSTALLING:
        case OtaStatus.INSTALLATION_DONE:
          schliessen();
          return;
        case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
          schliessen();
          if (context.mounted) {
            meldung(context, 'Bitte erlaube „Unbekannte Apps installieren“ für Bautagebuch und versuche es erneut.');
          }
          return;
        default:
          schliessen();
          if (context.mounted) meldung(context, 'Update fehlgeschlagen (${event.status.name}).');
          return;
      }
    }
  } catch (e) {
    schliessen();
    if (context.mounted) meldung(context, 'Update fehlgeschlagen: $e');
  } finally {
    fortschritt.dispose();
  }
}
