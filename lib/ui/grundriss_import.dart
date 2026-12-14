import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/plan_import.dart';
import '../data/projekt_store.dart';
import 'dialoge.dart';

/// Lässt eine Bild- oder PDF-Datei auswählen und speichert sie als Grundriss.
/// Gibt das aktualisierte Geschoss zurück, oder null bei Abbruch/Fehler.
Future<Geschoss?> grundrissImportieren(BuildContext context, ProjektStore store, Geschoss geschoss) async {
  final datei = await FilePicker.pickFile(
    dialogTitle: 'Plandatei für „${geschoss.name}“ wählen',
    type: FileType.custom,
    allowedExtensions: PlanImport.alleEndungen,
  );
  if (datei == null || !context.mounted) return null;

  final Uint8List bytes;
  try {
    bytes = await datei.readAsBytes();
  } catch (e) {
    if (context.mounted) meldung(context, 'Datei konnte nicht gelesen werden: $e');
    return null;
  }

  var seite = 1;
  if (PlanImport.istPdf(datei.name)) {
    final int seiten;
    try {
      seiten = await PlanImport.pdfSeitenzahl(bytes);
    } catch (e) {
      if (context.mounted) meldung(context, 'PDF konnte nicht geöffnet werden: $e');
      return null;
    }
    if (seiten > 1) {
      if (!context.mounted) return null;
      final gewaehlt = await _seiteWaehlen(context, seiten);
      if (gewaehlt == null) return null;
      seite = gewaehlt;
    }
  }

  if (!context.mounted) return null;
  final ergebnis = await _mitLadeanzeige(context, () async {
    final plan = PlanImport.istPdf(datei.name)
        ? await PlanImport.ausPdf(bytes, seite: seite)
        : await PlanImport.ausBild(bytes, datei.name);
    return store.planSpeichern(
      geschoss.id,
      bytes: plan.bytes,
      endung: plan.endung,
      breite: plan.breite,
      hoehe: plan.hoehe,
    );
  });
  return ergebnis;
}

Future<int?> _seiteWaehlen(BuildContext context, int seiten) {
  return showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text('Welche Seite? (PDF hat $seiten Seiten)'),
      children: [
        SizedBox(
          width: 300,
          height: 300,
          child: ListView(
            children: [
              for (var s = 1; s <= seiten; s++)
                ListTile(title: Text('Seite $s'), onTap: () => Navigator.pop(context, s)),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<T?> _mitLadeanzeige<T>(BuildContext context, Future<T> Function() arbeit) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 24),
            Expanded(child: Text('Plan wird importiert …')),
          ],
        ),
      ),
    ),
  );
  try {
    final ergebnis = await arbeit();
    if (context.mounted) Navigator.pop(context);
    return ergebnis;
  } catch (e) {
    if (context.mounted) {
      Navigator.pop(context);
      meldung(context, 'Import fehlgeschlagen: $e');
    }
    return null;
  }
}

/// Name für ein Geschoss aus dem Dateinamen: ohne Endung, Unterstriche als Leerzeichen.
String geschossNameAusDatei(String dateiname, {int? seite, int seiten = 1}) {
  var name = dateiname;
  final punkt = name.lastIndexOf('.');
  if (punkt > 0) name = name.substring(0, punkt);
  name = name.replaceAll('_', ' ').trim();
  if (name.isEmpty) name = 'Plan';
  return seiten > 1 && seite != null ? '$name (Seite $seite)' : name;
}

/// Mehrere Grundriss-Dateien auf einmal importieren. Jede Datei (bei PDFs jede Seite)
/// wird ein neues Geschoss mit dem Dateinamen als Namen. Gibt die Anzahl neuer Geschosse zurück.
Future<int> grundrisseMassenImport(BuildContext context, ProjektStore store) async {
  final dateien = await FilePicker.pickFiles(
    dialogTitle: 'Pläne auswählen (mehrere möglich)',
    type: FileType.custom,
    allowedExtensions: PlanImport.alleEndungen,
  );
  if (dateien.isEmpty || !context.mounted) return 0;

  final status = ValueNotifier<String>('Plan 1 von ${dateien.length} …');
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

  var anzahl = 0;
  final fehler = <String>[];
  for (var i = 0; i < dateien.length; i++) {
    final datei = dateien[i];
    status.value = 'Plan ${i + 1} von ${dateien.length}: ${datei.name}';
    try {
      final bytes = await datei.readAsBytes();
      if (PlanImport.istPdf(datei.name)) {
        final seiten = await PlanImport.pdfSeitenzahl(bytes);
        for (var s = 1; s <= seiten; s++) {
          if (seiten > 1) status.value = 'Plan ${i + 1} von ${dateien.length}: ${datei.name}, Seite $s/$seiten';
          final plan = await PlanImport.ausPdf(bytes, seite: s);
          final g = await store.geschossAnlegen(geschossNameAusDatei(datei.name, seite: s, seiten: seiten));
          await store.planSpeichern(
            g.id,
            bytes: plan.bytes,
            endung: plan.endung,
            breite: plan.breite,
            hoehe: plan.hoehe,
          );
          anzahl++;
        }
      } else {
        final plan = await PlanImport.ausBild(bytes, datei.name);
        final g = await store.geschossAnlegen(geschossNameAusDatei(datei.name));
        await store.planSpeichern(g.id, bytes: plan.bytes, endung: plan.endung, breite: plan.breite, hoehe: plan.hoehe);
        anzahl++;
      }
    } catch (e) {
      fehler.add(datei.name);
    }
  }

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
    meldung(
      context,
      '$anzahl Plan/Pläne importiert. Umbenennen: Plan lange drücken oder ⋮ → Umbenennen.'
      '${fehler.isEmpty ? '' : ' Nicht lesbar: ${fehler.join(', ')}'}',
    );
  }
  status.dispose();
  return anzahl;
}
