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
    dialogTitle: 'Grundriss für „${geschoss.name}“ wählen',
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
            Expanded(child: Text('Grundriss wird importiert …')),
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
