import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/ablage.dart';
import '../data/models.dart';
import '../bericht/bericht_dialog.dart';
import '../export/excel_export.dart';
import '../sync/foto_export.dart';
import '../data/projekt_store.dart';
import 'datei_ausgabe.dart';
import 'dialoge.dart';
import 'maengel.dart';
import 'ohne_plan_seite.dart';
import 'grundriss_import.dart';
import 'plan_seite.dart';

/// Zeigt die Pläne eines Projekts (Grundrisse, Anlagengrafiken, …).
class ProjektSeite extends StatefulWidget {
  const ProjektSeite({super.key, required this.ablage, required this.projekt});

  final Ablage ablage;
  final ProjektInfo projekt;

  @override
  State<ProjektSeite> createState() => _ProjektSeiteState();
}

class _ProjektSeiteState extends State<ProjektSeite> {
  ProjektStore? _store;
  int _ohnePlan = 0;
  List<Geschoss>? _geschosse;
  Object? _fehler;

  @override
  void initState() {
    super.initState();
    widget.ablage.aenderungen.addListener(_neuLaden);
    _start();
  }

  Future<void> _start() async {
    try {
      _store = await widget.ablage.oeffnen(widget.projekt);
      await _laden();
    } catch (e) {
      setState(() => _fehler = e);
    }
  }

  Future<void> _laden() async {
    final liste = await _store!.geschosse();
    final ohne = (await _store!.pins(ProjektStore.ohnePlanId)).length;
    if (mounted) {
      setState(() {
        _geschosse = liste;
        _ohnePlan = ohne;
      });
    }
  }

  void _neuLaden() {
    if (_store != null) _laden();
  }

  @override
  void dispose() {
    widget.ablage.aenderungen.removeListener(_neuLaden);
    _store?.schliessen();
    super.dispose();
  }

  Future<void> _neu() async {
    final werte = await texteAbfragen(
      context,
      titel: 'Leeren Plan anlegen',
      felder: const ['Name, z. B. Erdgeschoss, Heizung, Lüftungsschema'],
      bestaetigen: 'Hinzufügen',
    );
    if (werte == null || !mounted) return;
    final geschoss = await _store!.geschossAnlegen(werte[0]);
    await _laden();
    if (mounted) await _planImportieren(geschoss);
  }

  Future<void> _excel() async {
    try {
      final bytes = await excelExport(_store!);
      final name = '${sichererDateiname(widget.projekt.name)} – Pins ${heuteText()}.xlsx';
      if (!mounted) return;
      await dateiAusgeben(context, bytes, name, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    } catch (e) {
      if (mounted) meldung(context, 'Excel-Export fehlgeschlagen: $e');
    }
  }

  /// Ordner des letzten Foto-Exports dieses Projekts, falls vorhanden.
  Future<String?> _fotoOrdner() async {
    final export = widget.ablage.einstellungen.exportOrdner.value;
    if (export == null) return null;
    final ordner = p.join(export, FotoExport.dateiname(widget.projekt.name, ersatz: 'Projekt'));
    return await Directory(ordner).exists() ? ordner : null;
  }

  /// Foto-Export auf Knopfdruck: Plan mit Pins, ein Ordner je Pin, Pins.csv und Mängel.csv.
  /// PC: in einen gewählten Ordner. Handy: als ZIP zum Teilen oder Speichern.
  Future<void> _fotoExport() async {
    final android = Platform.isAndroid;
    final String ziel;
    if (android) {
      ziel = p.join(Directory.systemTemp.path, 'foto-export');
      final alt = Directory(ziel);
      if (await alt.exists()) await alt.delete(recursive: true);
    } else {
      final uri = await FilePicker.pickDirectory(
        dialogTitle: 'Zielordner für den Foto-Export wählen',
        initialDirectory: widget.ablage.einstellungen.exportOrdner.value,
      );
      if (uri == null || !mounted) return;
      ziel = uri.toFilePath(windows: Platform.isWindows);
      await widget.ablage.einstellungen.exportOrdnerSetzen(ziel);
    }
    if (!mounted) return;

    final status = ValueNotifier<String>('Export wird vorbereitet …');
    final navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 20),
              Expanded(
                child: ValueListenableBuilder<String>(valueListenable: status, builder: (_, t, _) => Text(t)),
              ),
            ],
          ),
        ),
      ),
    );
    String? fehler;
    String? zip;
    final export = FotoExport(widget.ablage, widget.projekt, ziel);
    try {
      await export.exportieren(fortschritt: (t) => status.value = t);
      if (android) {
        status.value = 'ZIP wird gepackt …';
        await File(p.join(export.wurzel, '.bautagebuch-export.json')).delete();
        zip = p.join(Directory.systemTemp.path, '${sichererDateiname(widget.projekt.name)} – Fotos ${heuteText()}.zip');
        await ZipFileEncoder().zipDirectory(Directory(export.wurzel), filename: zip, level: 0);
      }
    } catch (e) {
      fehler = '$e';
    } finally {
      navigator.pop();
      status.dispose();
    }
    if (!mounted) return;
    if (fehler != null) {
      meldung(context, 'Foto-Export fehlgeschlagen: $fehler');
    } else if (zip != null) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(zip, mimeType: 'application/zip')],
          title: p.basename(zip),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Foto-Export fertig: ${export.wurzel}'),
          action: SnackBarAction(label: 'Ordner öffnen', onPressed: () => _ordnerZeigen(export.wurzel)),
        ),
      );
    }
  }

  Future<void> _ordnerOeffnen() async {
    final fotos = await _fotoOrdner();
    if (!mounted) return;
    var ziel = widget.projekt.ordner;
    if (fotos != null) {
      final wahl = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Welchen Ordner öffnen?'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, fotos),
              child: const ListTile(
                leading: Icon(Icons.photo_library_outlined),
                title: Text('Fotos (lesbare Kopie)'),
                subtitle: Text('Letzter Foto-Export dieses Projekts'),
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, widget.projekt.ordner),
              child: const ListTile(
                leading: Icon(Icons.folder_outlined),
                title: Text('Projektdaten'),
                subtitle: Text('Datenbank, Pläne und Original-Fotos der App'),
              ),
            ),
          ],
        ),
      );
      if (wahl == null) return;
      ziel = wahl;
    }
    await _ordnerZeigen(ziel);
  }

  Future<void> _ordnerZeigen(String ziel) async {
    try {
      if (Platform.isWindows) {
        // explorer.exe meldet auch bei Erfolg oft Code 1, daher nur starten.
        await Process.start('explorer.exe', [ziel], mode: ProcessStartMode.detached);
      } else if (!await launchUrl(Uri.directory(ziel))) {
        throw Exception('Kein Programm zum Öffnen gefunden');
      }
    } catch (e) {
      if (mounted) meldung(context, 'Ordner konnte nicht geöffnet werden: $e');
    }
  }

  Future<void> _massenImport() async {
    await grundrisseMassenImport(context, _store!);
    await _laden();
  }

  Future<void> _planImportieren(Geschoss geschoss) async {
    final neu = await grundrissImportieren(context, _store!, geschoss);
    await _laden();
    if (neu != null && mounted) await _planOeffnen(neu);
  }

  Future<void> _planOeffnen(Geschoss geschoss) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PlanSeite(
          store: _store!,
          geschoss: geschoss,
          schlagworte: widget.ablage.schlagworte,
          aenderungen: widget.ablage.aenderungen,
        ),
      ),
    );
    await _laden();
  }

  Future<void> _umbenennen(Geschoss geschoss) async {
    final werte = await texteAbfragen(
      context,
      titel: 'Plan umbenennen',
      felder: const ['Name'],
      startwerte: [geschoss.name],
    );
    if (werte == null) return;
    await _store!.geschossUmbenennen(geschoss.id, werte[0]);
    await _laden();
  }

  Future<void> _loeschen(Geschoss geschoss) async {
    final ok = await bestaetigen(
      context,
      titel: 'Plan löschen?',
      text: '„${geschoss.name}“ wird aus dem Projekt entfernt.',
    );
    if (!ok) return;
    await _store!.geschossLoeschen(geschoss.id);
    await _laden();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.projekt.name),
        actions: [
          if (_store != null) ...[
            IconButton(
              tooltip: 'Mängel / Aufgaben',
              icon: const Icon(Icons.checklist),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => MaengelUebersichtSeite(store: _store!, schlagworte: widget.ablage.schlagworte),
                ),
              ),
            ),
            IconButton(
              tooltip: 'PDF-Bericht',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => berichtErstellen(context, _store!, widget.ablage.schlagworte),
            ),
            IconButton(
              tooltip: 'Excel-Export (alle Pins und Mängel)',
              icon: const Icon(Icons.table_chart_outlined),
              onPressed: _excel,
            ),
            IconButton(
              tooltip: 'Foto-Export (Plan mit Pins, Ordner je Pin, CSV)',
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: _fotoExport,
            ),
            if (!Platform.isAndroid && !Platform.isIOS)
              IconButton(
                tooltip: 'Ablageordner im Explorer öffnen',
                icon: const Icon(Icons.folder_open_outlined),
                onPressed: _ordnerOeffnen,
              ),
          ],
        ],
      ),
      floatingActionButton: _store == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'leer',
                  tooltip: 'Leeren Plan anlegen (Datei später)',
                  onPressed: _neu,
                  child: const Icon(Icons.add),
                ),
                const SizedBox(height: 12),
                FloatingActionButton.extended(
                  heroTag: 'import',
                  onPressed: _massenImport,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Pläne importieren'),
                ),
              ],
            ),
      body: _inhalt(),
    );
  }

  Widget _inhalt() {
    if (_fehler != null) return Center(child: Text('Projekt konnte nicht geöffnet werden: $_fehler'));
    final liste = _geschosse;
    if (liste == null) return const Center(child: CircularProgressIndicator());
    final ohnePlanKachel = ListTile(
      minVerticalPadding: 12,
      leading: const SizedBox(width: 72, height: 56, child: Icon(Icons.inventory_2_outlined, size: 36)),
      title: Text('Ohne Plan ($_ohnePlan)'),
      subtitle: const Text('Fotos, Notizen und Mängel ohne feste Stelle'),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => OhnePlanSeite(
              store: _store!,
              schlagworte: widget.ablage.schlagworte,
              aenderungen: widget.ablage.aenderungen,
            ),
          ),
        );
        await _laden();
      },
    );
    if (liste.isEmpty) {
      return ListView(
        children: [
          ohnePlanKachel,
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Noch keine Pläne.\nMit „Pläne importieren“ kannst du mehrere Grundrisse oder Anlagengrafiken (Bild oder PDF) auf einmal auswählen. '
              'Jede Datei wird ein Plan mit dem Dateinamen als Namen.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: liste.length + 1,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        if (i == liste.length) return ohnePlanKachel;
        final g = liste[i];
        return ListTile(
          minVerticalPadding: 12,
          leading: SizedBox(
            width: 72,
            height: 56,
            child: g.hatPlan
                ? Image.file(File(_store!.planPfad(g)), fit: BoxFit.contain, cacheWidth: 200)
                : const Icon(Icons.map_outlined, size: 36),
          ),
          title: Text(g.name),
          subtitle: Text(g.hatPlan ? '${g.planBreite} × ${g.planHoehe} px' : 'Noch keine Plandatei'),
          onTap: () => g.hatPlan ? _planOeffnen(g) : _planImportieren(g),
          onLongPress: () => _umbenennen(g),
          trailing: PopupMenuButton<String>(
            onSelected: (aktion) {
              switch (aktion) {
                case 'plan':
                  _planImportieren(g);
                case 'umbenennen':
                  _umbenennen(g);
                case 'loeschen':
                  _loeschen(g);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'plan', child: Text(g.hatPlan ? 'Plandatei ersetzen' : 'Plandatei importieren')),
              const PopupMenuItem(value: 'umbenennen', child: Text('Umbenennen')),
              const PopupMenuItem(value: 'loeschen', child: Text('Löschen')),
            ],
          ),
        );
      },
    );
  }
}
