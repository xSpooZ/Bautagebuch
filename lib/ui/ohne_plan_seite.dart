import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/projekt_store.dart';
import '../data/schlagworte.dart';
import 'dialoge.dart';
import 'foto_quellen.dart';
import 'pin_seite.dart';
import 'plan_seite.dart';

/// Einträge eines Projekts, die keinem Plan und keiner Stelle zugeordnet sind.
class OhnePlanSeite extends StatefulWidget {
  const OhnePlanSeite({super.key, required this.store, required this.schlagworte, this.aenderungen});

  final ProjektStore store;
  final Schlagworte schlagworte;
  final Listenable? aenderungen;

  @override
  State<OhnePlanSeite> createState() => _OhnePlanSeiteState();
}

class _OhnePlanSeiteState extends State<OhnePlanSeite> {
  static const _id = ProjektStore.ohnePlanId;
  List<Pin>? _pins;
  Map<String, PinInfo> _infos = {};
  Map<String, int> _maengel = {};
  Map<String, Foto?> _erstes = {};

  @override
  void initState() {
    super.initState();
    widget.aenderungen?.addListener(_laden);
    _laden();
  }

  @override
  void dispose() {
    widget.aenderungen?.removeListener(_laden);
    super.dispose();
  }

  Future<void> _laden() async {
    final pins = (await widget.store.pins(_id)).reversed.toList(); // neueste oben
    final infos = await widget.store.pinInfos(_id);
    final maengel = await widget.store.offeneMaengel(_id);
    final erstes = <String, Foto?>{};
    for (final p in pins) {
      if ((infos[p.id]?.fotoAnzahl ?? 0) > 0) erstes[p.id] = (await widget.store.fotos(p.id)).firstOrNull;
    }
    if (mounted) {
      setState(() {
        _pins = pins;
        _infos = infos;
        _maengel = maengel;
        _erstes = erstes;
      });
    }
  }

  Future<void> _neu() async {
    final wahl = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Neuer Eintrag ohne Plan')),
              if (kameraVerfuegbar)
                ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: const Text('Foto aufnehmen'),
                  onTap: () => Navigator.pop(context, 'kamera'),
                ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(Platform.isAndroid ? 'Fotos aus Galerie' : 'Fotos auswählen'),
                onTap: () => Navigator.pop(context, 'auswahl'),
              ),
              ListTile(
                leading: const Icon(Icons.note_add_outlined),
                title: const Text('Eintrag ohne Foto'),
                onTap: () => Navigator.pop(context, 'leer'),
              ),
            ],
          ),
        ),
      ),
    );
    if (wahl == null || !mounted) return;
    var bilder = <BildQuelle>[];
    try {
      if (wahl == 'kamera') bilder = await fotoAufnehmen();
      if (wahl == 'auswahl') bilder = await fotosAuswaehlen();
    } catch (e) {
      if (mounted) meldung(context, 'Fotos konnten nicht geöffnet werden: $e');
      return;
    }
    if (wahl != 'leer' && bilder.isEmpty) return;
    final pin = await widget.store.pinAnlegen(_id, x: 0, y: 0);
    if (bilder.isNotEmpty && mounted) await fotosSpeichern(context, widget.store, pin.id, bilder);
    await _laden();
    if (mounted) await _oeffnen(pin, neu: true);
  }

  Future<void> _oeffnen(Pin pin, {bool neu = false}) async {
    final aktion = await Navigator.push<PinAktion>(
      context,
      MaterialPageRoute(
        builder: (_) => PinSeite(
          store: widget.store,
          pin: pin,
          geschossName: 'Ohne Plan',
          schlagworte: widget.schlagworte,
          neu: neu,
        ),
      ),
    );
    await _laden();
    if (aktion == PinAktion.aufPlan && mounted) {
      final aktuell = await widget.store.pin(pin.id);
      if (aktuell != null && mounted) await aufPlanSetzen(context, widget.store, widget.schlagworte, aktuell);
      await _laden();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pins = _pins;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('Ohne Plan${pins == null ? '' : ' (${pins.length})'}')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _neu,
        icon: const Icon(Icons.add),
        label: const Text('Neuer Eintrag'),
      ),
      body: pins == null
          ? const Center(child: CircularProgressIndicator())
          : pins.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Hier landen Fotos, Notizen und Mängel, die zu keinem Plan oder keiner bestimmten Stelle gehören.\n'
                  'Über das Menü eines Eintrags kannst du ihn später auf einen Plan setzen.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: pins.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final p = pins[i];
                final foto = _erstes[p.id];
                final anzahl = _infos[p.id]?.fotoAnzahl ?? 0;
                final offen = _maengel[p.id] ?? 0;
                final schlagworte = [for (final k in Kategorie.values) ?p.schlagwort(k)];
                return ListTile(
                  minVerticalPadding: 10,
                  leading: SizedBox(
                    width: 64,
                    height: 56,
                    child: foto == null
                        ? const Icon(Icons.notes, size: 32)
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Image.file(File(widget.store.vorschauPfad(foto)), fit: BoxFit.cover),
                          ),
                  ),
                  title: Text(['Nr. ${p.nummer}', ...schlagworte].join(' · ')),
                  subtitle: Text(
                    [
                      if (p.notiz.isNotEmpty) p.notiz.split('\n').first,
                      '$anzahl Fotos${offen > 0 ? ' · $offen Mängel offen' : ''}',
                    ].join('\n'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: offen > 0 ? Icon(Icons.error, color: theme.colorScheme.error) : null,
                  onTap: () => _oeffnen(p),
                );
              },
            ),
    );
  }
}

/// Lässt einen Plan wählen und öffnet ihn, damit der Eintrag mit einem Tippen platziert wird.
Future<void> aufPlanSetzen(BuildContext context, ProjektStore store, Schlagworte schlagworte, Pin pin) async {
  final plaene = (await store.geschosse()).where((g) => g.hatPlan).toList();
  if (!context.mounted) return;
  if (plaene.isEmpty) {
    meldung(context, 'Es gibt noch keinen Plan mit Plandatei.');
    return;
  }
  final plan = await showDialog<Geschoss>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text('Nr. ${pin.nummer} auf welchen Plan?'),
      children: [
        for (final g in plaene) SimpleDialogOption(onPressed: () => Navigator.pop(context, g), child: Text(g.name)),
      ],
    ),
  );
  if (plan == null || !context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PlanSeite(store: store, geschoss: plan, schlagworte: schlagworte, platzieren: pin),
    ),
  );
}
