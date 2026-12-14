import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/projekt_store.dart';
import '../data/schlagworte.dart';
import 'dialoge.dart';
import 'ohne_plan_seite.dart';
import 'pin_seite.dart';

String datumText(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Zeile mit Frist, Zuständigem und Status eines Mangels.
String mangelUnterzeile(Mangel m) {
  final teile = <String>[
    if (m.frist != null) 'Frist ${datumText(m.frist!)}${m.ueberfaellig ? ' (überfällig)' : ''}',
    if (m.zustaendig.isNotEmpty) m.zustaendig,
    if (m.erledigt) 'erledigt${m.erledigtAm == null ? '' : ' am ${datumText(m.erledigtAm!)}'}',
  ];
  return teile.join(' · ');
}

/// Dialog zum Anlegen oder Bearbeiten. Gibt true zurück, wenn gespeichert oder gelöscht wurde.
Future<bool> mangelBearbeiten(BuildContext context, ProjektStore store, String pinId, {Mangel? mangel}) async {
  final vorschlaege = await store.zustaendige();
  if (!context.mounted) return false;
  final ergebnis = await showDialog<bool>(
    context: context,
    builder: (_) => _MangelDialog(store: store, pinId: pinId, mangel: mangel, vorschlaege: vorschlaege),
  );
  return ergebnis ?? false;
}

class _MangelDialog extends StatefulWidget {
  const _MangelDialog({required this.store, required this.pinId, this.mangel, required this.vorschlaege});

  final ProjektStore store;
  final String pinId;
  final Mangel? mangel;
  final List<String> vorschlaege;

  @override
  State<_MangelDialog> createState() => _MangelDialogState();
}

class _MangelDialogState extends State<_MangelDialog> {
  late final _titel = TextEditingController(text: widget.mangel?.titel ?? '');
  late final _beschreibung = TextEditingController(text: widget.mangel?.beschreibung ?? '');
  late String _zustaendig = widget.mangel?.zustaendig ?? '';
  late DateTime? _frist = widget.mangel?.frist;

  @override
  void dispose() {
    _titel.dispose();
    _beschreibung.dispose();
    super.dispose();
  }

  Future<void> _fristWaehlen() async {
    final heute = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _frist ?? heute.add(const Duration(days: 7)),
      firstDate: DateTime(heute.year - 5),
      lastDate: DateTime(heute.year + 10),
      helpText: 'Frist wählen',
    );
    if (d != null) setState(() => _frist = d);
  }

  Future<void> _speichern() async {
    final titel = _titel.text.trim();
    if (titel.isEmpty) return;
    final m = widget.mangel;
    if (m == null) {
      await widget.store.mangelAnlegen(
        widget.pinId,
        titel: titel,
        beschreibung: _beschreibung.text,
        frist: _frist,
        zustaendig: _zustaendig,
      );
    } else {
      await widget.store.mangelAendern(
        m.id,
        titel: titel,
        beschreibung: _beschreibung.text,
        frist: _frist,
        zustaendig: _zustaendig,
      );
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _loeschen() async {
    final ok = await bestaetigen(context, titel: 'Mangel löschen?', text: _titel.text, ja: 'Löschen');
    if (!ok) return;
    await widget.store.mangelLoeschen(widget.mangel!.id);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.mangel == null ? 'Neuer Mangel / Aufgabe' : 'Mangel / Aufgabe'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _titel,
              autofocus: widget.mangel == null,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Titel', hintText: 'z. B. Putzriss ausbessern'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _beschreibung,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(labelText: 'Beschreibung'),
            ),
            const SizedBox(height: 8),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: _zustaendig),
              optionsBuilder: (v) =>
                  widget.vorschlaege.where((s) => s.toLowerCase().contains(v.text.toLowerCase()) && s != v.text),
              onSelected: (s) => _zustaendig = s,
              fieldViewBuilder: (context, controller, fokus, _) => TextField(
                controller: controller,
                focusNode: fokus,
                onChanged: (s) => _zustaendig = s,
                decoration: const InputDecoration(labelText: 'Zuständig', hintText: 'Firma oder Person'),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.event_outlined),
                const SizedBox(width: 12),
                Expanded(child: Text(_frist == null ? 'Keine Frist' : 'Frist: ${datumText(_frist!)}')),
                TextButton(onPressed: _fristWaehlen, child: const Text('Wählen')),
                if (_frist != null)
                  IconButton(
                    tooltip: 'Frist entfernen',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _frist = null),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
    actions: [
      if (widget.mangel != null) TextButton(onPressed: _loeschen, child: const Text('Löschen')),
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
      FilledButton(onPressed: _titel.text.trim().isEmpty ? null : _speichern, child: const Text('Speichern')),
    ],
  );
}

/// Mängel eines Pins, für die Pin-Seite.
class MaengelListe extends StatefulWidget {
  const MaengelListe({super.key, required this.store, required this.pinId});

  final ProjektStore store;
  final String pinId;

  @override
  State<MaengelListe> createState() => _MaengelListeState();
}

class _MaengelListeState extends State<MaengelListe> {
  List<Mangel> _liste = const [];

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden() async {
    final l = await widget.store.maengel(widget.pinId);
    if (mounted) setState(() => _liste = l);
  }

  Future<void> _bearbeiten([Mangel? m]) async {
    if (await mangelBearbeiten(context, widget.store, widget.pinId, mangel: m)) await _laden();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offen = _liste.where((m) => !m.erledigt).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Mängel / Aufgaben${_liste.isEmpty ? '' : ' ($offen offen)'}',
                style: theme.textTheme.titleMedium,
              ),
            ),
            TextButton.icon(onPressed: _bearbeiten, icon: const Icon(Icons.add), label: const Text('Hinzufügen')),
          ],
        ),
        for (final m in _liste)
          MangelKachel(
            mangel: m,
            onTap: () => _bearbeiten(m),
            onErledigt: (v) async {
              await widget.store.mangelErledigt(m.id, v);
              await _laden();
            },
          ),
      ],
    );
  }
}

class MangelKachel extends StatelessWidget {
  const MangelKachel({super.key, required this.mangel, required this.onTap, required this.onErledigt, this.vorne});

  final Mangel mangel;
  final VoidCallback onTap;
  final ValueChanged<bool> onErledigt;

  /// Optional, z. B. „Pin 12 · EG“.
  final String? vorne;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unter = [?vorne, mangelUnterzeile(mangel)].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(value: mangel.erledigt, onChanged: (v) => onErledigt(v ?? false)),
      title: Text(
        mangel.titel,
        style: mangel.erledigt ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
      ),
      subtitle: unter.isEmpty
          ? null
          : Text(unter, style: mangel.ueberfaellig ? TextStyle(color: theme.colorScheme.error) : null),
      onTap: onTap,
    );
  }
}

/// Alle Mängel eines Projekts mit Filter.
class MaengelUebersichtSeite extends StatefulWidget {
  const MaengelUebersichtSeite({super.key, required this.store, required this.schlagworte});

  final ProjektStore store;
  final Schlagworte schlagworte;

  @override
  State<MaengelUebersichtSeite> createState() => _MaengelUebersichtSeiteState();
}

enum _Ansicht { offen, ueberfaellig, erledigt, alle }

class _MaengelUebersichtSeiteState extends State<MaengelUebersichtSeite> {
  List<MangelEintrag>? _liste;
  _Ansicht _ansicht = _Ansicht.offen;
  String? _zustaendig;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden() async {
    final l = await widget.store.alleMaengel();
    if (mounted) setState(() => _liste = l);
  }

  Future<void> _pinOeffnen(MangelEintrag e) async {
    final aktion = await Navigator.push<PinAktion>(
      context,
      MaterialPageRoute<PinAktion>(
        builder: (_) =>
            PinSeite(store: widget.store, pin: e.pin, geschossName: e.plan.name, schlagworte: widget.schlagworte),
      ),
    );
    if (aktion == PinAktion.aufPlan && mounted) {
      final pin = await widget.store.pin(e.pin.id);
      if (pin != null && mounted) await aufPlanSetzen(context, widget.store, widget.schlagworte, pin);
    }
    await _laden();
  }

  @override
  Widget build(BuildContext context) {
    final alle = _liste;
    final zustaendige = {
      for (final e in alle ?? const <MangelEintrag>[])
        if (e.mangel.zustaendig.isNotEmpty) e.mangel.zustaendig,
    }.toList()..sort();
    final gefiltert = [
      for (final e in alle ?? const <MangelEintrag>[])
        if (switch (_ansicht) {
              _Ansicht.offen => !e.mangel.erledigt,
              _Ansicht.ueberfaellig => e.mangel.ueberfaellig,
              _Ansicht.erledigt => e.mangel.erledigt,
              _Ansicht.alle => true,
            } &&
            (_zustaendig == null || e.mangel.zustaendig == _zustaendig))
          e,
    ];
    int zahl(bool Function(Mangel) f) => (alle ?? const <MangelEintrag>[]).where((e) => f(e.mangel)).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Mängel / Aufgaben')),
      body: alle == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(
                    children: [
                      for (final (a, text) in [
                        (_Ansicht.offen, 'Offen (${zahl((m) => !m.erledigt)})'),
                        (_Ansicht.ueberfaellig, 'Überfällig (${zahl((m) => m.ueberfaellig)})'),
                        (_Ansicht.erledigt, 'Erledigt (${zahl((m) => m.erledigt)})'),
                        (_Ansicht.alle, 'Alle (${alle.length})'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(text),
                            selected: _ansicht == a,
                            onSelected: (_) => setState(() => _ansicht = a),
                          ),
                        ),
                      if (zustaendige.isNotEmpty)
                        DropdownButton<String?>(
                          value: zustaendige.contains(_zustaendig) ? _zustaendig : null,
                          hint: const Text('Alle Zuständigen'),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('Alle Zuständigen')),
                            for (final z in zustaendige) DropdownMenuItem<String?>(value: z, child: Text(z)),
                          ],
                          onChanged: (z) => setState(() => _zustaendig = z),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: gefiltert.isEmpty
                      ? const Center(child: Text('Keine Einträge.'))
                      : ListView(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            for (final e in gefiltert)
                              MangelKachel(
                                mangel: e.mangel,
                                vorne: 'Pin ${e.pin.nummer} · ${e.plan.name}',
                                onTap: () => _pinOeffnen(e),
                                onErledigt: (v) async {
                                  await widget.store.mangelErledigt(e.mangel.id, v);
                                  await _laden();
                                },
                              ),
                          ],
                        ),
                ),
              ],
            ),
    );
  }
}
