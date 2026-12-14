import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../ui/dialoge.dart';
import 'update_pruefer.dart';
import 'windows_update.dart';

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
            : 'Build ${update!.build} ist verfügbar. Das Programm lädt die neue Version, schließt sich kurz '
                  'und startet danach von selbst neu. Deine Projekte bleiben erhalten.',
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
  } else if (Platform.isWindows) {
    await _windowsInstallieren(context, update);
  } else {
    await launchUrl(Uri.parse(update.zipUrl), mode: LaunchMode.externalApplication);
  }
}

/// Zeigt einen Fortschrittsdialog; der zurückgegebene Notifier setzt den Text.
ValueNotifier<String> _fortschrittZeigen(BuildContext context) {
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
            child: ValueListenableBuilder<String>(valueListenable: fortschritt, builder: (_, text, _) => Text(text)),
          ),
        ],
      ),
    ),
  );
  return fortschritt;
}

Future<void> _windowsInstallieren(BuildContext context, VerfuegbaresUpdate update) async {
  if (!await WindowsUpdate.ordnerBeschreibbar(WindowsUpdate.programmOrdner)) {
    if (context.mounted) {
      meldung(context, 'Der Programmordner ist schreibgeschützt. Die neue Version wird im Browser heruntergeladen.');
    }
    await launchUrl(Uri.parse(update.zipUrl), mode: LaunchMode.externalApplication);
    return;
  }
  if (!context.mounted) return;
  final fortschritt = _fortschrittZeigen(context);
  try {
    final arbeit = await WindowsUpdate.arbeitsOrdner();
    final zip = File(p.join(arbeit.path, 'Bautagebuch-Windows.zip'));
    await WindowsUpdate.herunterladen(
      update.zipUrl,
      zip,
      fortschritt: (prozent) => fortschritt.value = prozent < 0 ? 'Download läuft …' : 'Download: $prozent %',
    );
    fortschritt.value = 'Neustart …';
    await WindowsUpdate.einspielenUndNeustarten(zip, arbeit);
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      meldung(context, 'Update fehlgeschlagen: $e');
    }
    fortschritt.dispose();
  }
}

/// Meldet beim Start, wenn das letzte automatische Update unter Windows nicht geklappt hat.
Future<void> letztesUpdatePruefen(BuildContext context) async {
  if (!Platform.isWindows) return;
  try {
    final text = await WindowsUpdate.aufraeumen();
    if (text == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update hat nicht geklappt'),
        content: Text('Die alte Version läuft weiter. Bitte später erneut versuchen.\n\n$text'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  } catch (_) {}
}

/// Kleines Fenster, das die neue Version beim Einspielen zeigt.
class UpdateInstallierenApp extends StatefulWidget {
  const UpdateInstallierenApp({super.key, required this.args});

  final List<String> args;

  @override
  State<UpdateInstallierenApp> createState() => _UpdateInstallierenAppState();
}

class _UpdateInstallierenAppState extends State<UpdateInstallierenApp> {
  final _status = ValueNotifier<String>('Update wird installiert …');

  @override
  void initState() {
    super.initState();
    WindowsUpdate.installieren(widget.args, status: (s) => _status.value = s);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            ValueListenableBuilder<String>(valueListenable: _status, builder: (_, s, _) => Text(s)),
          ],
        ),
      ),
    ),
  );
}

Future<void> _androidInstallieren(BuildContext context, VerfuegbaresUpdate update) async {
  final fortschritt = _fortschrittZeigen(context);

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
