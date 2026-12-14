import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/plan_filter.dart';
import '../data/plan_import.dart';
import '../data/projekt_store.dart';
import '../data/schlagworte.dart';
import 'dialoge.dart';
import 'filter_sheet.dart';
import 'foto_quellen.dart';
import 'grundriss_import.dart';
import 'pin_marker.dart';
import 'pin_seite.dart';

/// Grundriss mit Pins. Antippen setzt einen neuen Pin, am PC können Fotos
/// direkt auf den Plan gezogen werden.
class PlanSeite extends StatefulWidget {
  const PlanSeite({
    super.key,
    required this.store,
    required this.geschoss,
    required this.schlagworte,
    this.aenderungen,
    this.platzieren,
  });

  final ProjektStore store;
  final Geschoss geschoss;
  final Schlagworte schlagworte;

  /// Meldet Änderungen durch den Abgleich.
  final Listenable? aenderungen;

  /// Eintrag ohne Plan, der mit dem ersten Antippen hier platziert wird.
  final Pin? platzieren;

  @override
  State<PlanSeite> createState() => _PlanSeiteState();
}

class _PlanSeiteState extends State<PlanSeite> {
  late Geschoss _geschoss = widget.geschoss;
  final _transform = TransformationController();
  List<Pin> _pins = [];
  Map<String, PinInfo> _infos = {};
  Map<String, int> _maengel = {};
  final _filter = PlanFilter();

  List<Pin> get _sichtbar => _pins.where((p) => _filter.passt(p, _infos[p.id])).toList();

  /// Pin, der gerade verschoben wird (nächstes Antippen setzt die neue Position).
  late Pin? _verschieben = widget.platzieren;

  /// Vorläufige Markierung, während gefragt wird, was an diese Stelle soll.
  Offset? _vorschau;
  bool _ziehtDatei = false;

  /// Fläche des Plans im Inhalt des InteractiveViewer (wird beim Layout berechnet).
  Rect _planRect = Rect.zero;

  @override
  void initState() {
    super.initState();
    widget.aenderungen?.addListener(_laden);
    _laden();
  }

  @override
  void dispose() {
    widget.aenderungen?.removeListener(_laden);
    _transform.dispose();
    super.dispose();
  }

  Future<void> _laden() async {
    final pins = await widget.store.pins(_geschoss.id);
    final infos = await widget.store.pinInfos(_geschoss.id);
    final maengel = await widget.store.offeneMaengel(_geschoss.id);
    if (mounted) {
      setState(() {
        _pins = pins;
        _infos = infos;
        _maengel = maengel;
      });
    }
  }

  Future<void> _ersetzen() async {
    final neu = await grundrissImportieren(context, widget.store, _geschoss);
    if (neu != null && mounted) {
      setState(() => _geschoss = neu);
      _transform.value = Matrix4.identity();
    }
  }

  /// Wandelt eine Bildschirmposition (relativ zur Planfläche) in Plan-Koordinaten 0..1 um.
  Offset? _relativ(Offset lokal) {
    final szene = _transform.toScene(lokal);
    if (!_planRect.contains(szene)) return null;
    return Offset((szene.dx - _planRect.left) / _planRect.width, (szene.dy - _planRect.top) / _planRect.height);
  }

  Future<void> _tippen(Offset lokal) async {
    final rel = _relativ(lokal);
    if (rel == null) return;

    final verschieben = _verschieben;
    if (verschieben != null) {
      if (verschieben.geschossId == _geschoss.id) {
        await widget.store.pinVerschieben(verschieben.id, rel.dx, rel.dy);
      } else {
        await widget.store.pinZuordnen(verschieben.id, _geschoss.id, x: rel.dx, y: rel.dy);
      }
      setState(() => _verschieben = null);
      await _laden();
      return;
    }

    setState(() => _vorschau = rel);
    final wahl = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      // Im Querformat ist wenig Höhe: scrollbar und bei Bedarf höher als die halbe Bildschirmhöhe.
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Neuer Pin an dieser Stelle')),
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
                leading: const Icon(Icons.push_pin_outlined),
                title: const Text('Pin ohne Foto setzen'),
                onTap: () => Navigator.pop(context, 'leer'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _vorschau = null);
    if (wahl == null) return;

    var bilder = <BildQuelle>[];
    try {
      if (wahl == 'kamera') bilder = await fotoAufnehmen();
      if (wahl == 'auswahl') bilder = await fotosAuswaehlen();
    } catch (e) {
      if (mounted) meldung(context, 'Fotos konnten nicht geöffnet werden: $e');
      return;
    }
    if (wahl != 'leer' && bilder.isEmpty) return;
    await _pinMitFotos(rel, bilder, oeffnen: true);
  }

  Future<void> _pinMitFotos(Offset rel, List<BildQuelle> bilder, {required bool oeffnen}) async {
    final pin = await widget.store.pinAnlegen(_geschoss.id, x: rel.dx, y: rel.dy);
    if (bilder.isNotEmpty && mounted) await fotosSpeichern(context, widget.store, pin.id, bilder);
    await _laden();
    if (oeffnen && mounted) await _pinOeffnen(pin, neu: true);
  }

  Future<void> _pinOeffnen(Pin pin, {bool neu = false}) async {
    final aktion = await Navigator.push<PinAktion>(
      context,
      MaterialPageRoute(
        builder: (_) => PinSeite(
          store: widget.store,
          pin: pin,
          geschossName: _geschoss.name,
          schlagworte: widget.schlagworte,
          neu: neu,
        ),
      ),
    );
    await _laden();
    if (aktion == PinAktion.verschieben && mounted) {
      final aktuell = _pins.where((p) => p.id == pin.id).firstOrNull;
      setState(() => _verschieben = aktuell);
    }
  }

  Future<void> _filterOeffnen() async {
    await zeigeFilter(context, filter: _filter, pins: _pins, infos: _infos, schlagworte: widget.schlagworte);
    if (mounted) setState(() {});
  }

  /// Zustände, die auf diesem Plan vorkommen, mit ihrer Farbe.
  Widget _legende() {
    final zustaende = <String>{for (final p in _pins) ?p.zustand};
    if (zustaende.isEmpty) return const SizedBox.shrink();
    final reihenfolge = widget.schlagworte.werte(Kategorie.zustand);
    final sortiert = zustaende.toList()
      ..sort((a, b) {
        final ia = reihenfolge.indexOf(a), ib = reihenfolge.indexOf(b);
        return (ia < 0 ? 999 : ia).compareTo(ib < 0 ? 999 : ib);
      });
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          for (final z in sortiert)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(radius: 6, backgroundColor: Color(widget.schlagworte.farbe(z) ?? 0xFF9E9E9E)),
                const SizedBox(width: 6),
                Text('$z (${_pins.where((p) => p.zustand == z).length})', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _dateienAbgelegt(DropDoneDetails details) async {
    setState(() => _ziehtDatei = false);
    final rel = _relativ(details.localPosition);
    if (rel == null) {
      meldung(context, 'Bitte die Fotos direkt auf den Plan ziehen.');
      return;
    }
    final bilder = [
      for (final f in details.files)
        if (PlanImport.bildEndungen.any((e) => f.name.toLowerCase().endsWith('.$e'))) await BildQuelle.ausXFile(f),
    ];
    if (bilder.isEmpty) {
      if (mounted) meldung(context, 'Nur JPG- und PNG-Fotos können abgelegt werden.');
      return;
    }
    await _pinMitFotos(rel, bilder, oeffnen: false);
    if (mounted) meldung(context, '${bilder.length} Foto(s) als neuer Pin abgelegt.');
  }

  @override
  Widget build(BuildContext context) {
    final g = _geschoss;
    return Scaffold(
      appBar: AppBar(
        title: Text(g.name),
        actions: [
          IconButton(
            tooltip: 'Filter',
            icon: Badge(
              isLabelVisible: _filter.aktiv,
              label: Text('${_filter.anzahlAktiv}'),
              child: Icon(_filter.aktiv ? Icons.filter_alt : Icons.filter_alt_outlined),
            ),
            onPressed: _filterOeffnen,
          ),
          IconButton(
            tooltip: 'Ansicht zurücksetzen',
            icon: const Icon(Icons.fit_screen),
            onPressed: () => _transform.value = Matrix4.identity(),
          ),
          IconButton(tooltip: 'Plandatei ersetzen', icon: const Icon(Icons.upload_file), onPressed: _ersetzen),
        ],
      ),
      body: !g.hatPlan
          ? const Center(child: Text('Keine Plandatei vorhanden.'))
          : Column(
              children: [
                if (_verschieben != null)
                  MaterialBanner(
                    content: Text('Tippe auf die neue Position für Pin ${_verschieben!.nummer}.'),
                    actions: [
                      TextButton(onPressed: () => setState(() => _verschieben = null), child: const Text('Abbrechen')),
                    ],
                  ),
                if (_filter.aktiv)
                  Material(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.filter_alt),
                      title: Text('Filter aktiv: ${_sichtbar.length} von ${_pins.length} Pins sichtbar'),
                      trailing: TextButton(
                        onPressed: () => setState(_filter.zuruecksetzen),
                        child: const Text('Zurücksetzen'),
                      ),
                    ),
                  ),
                Expanded(child: _plan(g)),
                _legende(),
                if (_pins.isEmpty && _verschieben == null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      Platform.isAndroid
                          ? 'Tippe auf den Plan, um dort ein Foto zu verorten.'
                          : 'Klicke auf den Plan oder ziehe Fotos aus dem Explorer direkt auf die Stelle.',
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _plan(Geschoss g) {
    return LayoutBuilder(
      builder: (context, box) {
        final ansicht = Size(box.maxWidth, box.maxHeight);
        final faktor = [ansicht.width / g.planBreite!, ansicht.height / g.planHoehe!].reduce((a, b) => a < b ? a : b);
        final planGroesse = Size(g.planBreite! * faktor, g.planHoehe! * faktor);
        _planRect =
            Offset((ansicht.width - planGroesse.width) / 2, (ansicht.height - planGroesse.height) / 2) & planGroesse;

        final inhalt = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tippen(d.localPosition),
          child: InteractiveViewer(
            transformationController: _transform,
            minScale: 0.5,
            maxScale: 12,
            boundaryMargin: const EdgeInsets.all(200),
            child: SizedBox(
              width: ansicht.width,
              height: ansicht.height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fromRect(
                    rect: _planRect,
                    child: Image.file(
                      File(widget.store.planPfad(g)),
                      key: ValueKey(g.planDatei),
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                  ListenableBuilder(
                    listenable: _transform,
                    builder: (context, _) => Stack(clipBehavior: Clip.none, children: _pinWidgets()),
                  ),
                ],
              ),
            ),
          ),
        );

        return ColoredBox(
          color: _ziehtDatei
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Platform.isAndroid
              ? inhalt
              : DropTarget(
                  onDragEntered: (_) => setState(() => _ziehtDatei = true),
                  onDragExited: (_) => setState(() => _ziehtDatei = false),
                  onDragDone: _dateienAbgelegt,
                  child: inhalt,
                ),
        );
      },
    );
  }

  Color? _farbe(Pin pin) {
    final f = widget.schlagworte.farbe(pin.zustand);
    return f == null ? null : Color(f);
  }

  List<Widget> _pinWidgets() {
    final zoom = _transform.value.getMaxScaleOnAxis();
    const m = PinMarker.groesse;
    Offset punkt(double x, double y) =>
        Offset(_planRect.left + x * _planRect.width, _planRect.top + y * _planRect.height);

    Widget platzieren(Offset p, Widget kind) => Positioned(
      left: p.dx - m / 2,
      top: p.dy - m / 2,
      width: m,
      height: m,
      child: Transform.scale(scale: 1 / zoom, child: kind),
    );

    return [
      for (final pin in _sichtbar)
        platzieren(
          punkt(pin.x, pin.y),
          Stack(
            alignment: Alignment.center,
            children: [
              IgnorePointer(
                child: PinMarker(
                  nummer: pin.nummer,
                  richtung: pin.richtung,
                  farbe: _farbe(pin),
                  fotoAnzahl: _infos[pin.id]?.fotoAnzahl ?? 0,
                  offeneMaengel: _maengel[pin.id] ?? 0,
                  markiert: _verschieben?.id == pin.id,
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _verschieben == null ? () => _pinOeffnen(pin) : null,
                child: const SizedBox(width: 40, height: 40),
              ),
            ],
          ),
        ),
      if (_vorschau != null)
        platzieren(
          punkt(_vorschau!.dx, _vorschau!.dy),
          const IgnorePointer(child: Icon(Icons.add_location_alt, size: 40, color: Colors.orange)),
        ),
    ];
  }
}
