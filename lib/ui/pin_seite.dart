import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/projekt_store.dart';
import '../data/schlagworte.dart';
import 'dialoge.dart';
import 'foto_quellen.dart';
import 'foto_seite.dart';
import 'maengel.dart';
import 'format.dart';
import 'richtung_waehler.dart';

/// Was die Planansicht nach dem Schließen der Pin-Seite tun soll.
enum PinAktion { verschieben, aufPlan }

/// Details eines Pins: Fotos, Blickrichtung, Notiz.
class PinSeite extends StatefulWidget {
  const PinSeite({
    super.key,
    required this.store,
    required this.pin,
    required this.geschossName,
    required this.schlagworte,
    this.neu = false,
  });

  final ProjektStore store;
  final Pin pin;
  final String geschossName;
  final Schlagworte schlagworte;

  /// Pin wurde gerade erst angelegt: „Abbrechen“ entfernt ihn wieder.
  final bool neu;

  @override
  State<PinSeite> createState() => _PinSeiteState();
}

class _PinSeiteState extends State<PinSeite> {
  /// Zuletzt gewählter Zustand des Schlagwort-Abschnitts (gilt, solange die App läuft).
  static bool _schlagworteOffen = false;

  late final Pin _pin = widget.pin;
  List<Foto> _fotos = [];

  // Entwurf: wird erst mit „Speichern“ übernommen.
  late double? _richtung = widget.pin.richtung;
  late final _notiz = TextEditingController(text: widget.pin.notiz);
  final _neueFotos = <String>{};
  late final Map<Kategorie, String?> _schlagworte = {for (final k in Kategorie.values) k: widget.pin.schlagwort(k)};

  bool get _schlagworteGeaendert => Kategorie.values.any((k) => _schlagworte[k] != _pin.schlagwort(k));

  @override
  void initState() {
    super.initState();
    _fotosLaden();
  }

  @override
  void dispose() {
    _notiz.dispose();
    super.dispose();
  }

  bool get _geaendert =>
      _schlagworteGeaendert || _richtung != _pin.richtung || _notiz.text.trim() != _pin.notiz || _neueFotos.isNotEmpty;

  Future<void> _fotosLaden() async {
    final liste = await widget.store.fotos(_pin.id);
    if (mounted) setState(() => _fotos = liste);
  }

  Future<void> _uebernehmen() async {
    if (_richtung != _pin.richtung) await widget.store.pinRichtung(_pin.id, _richtung);
    final text = _notiz.text.trim();
    if (text != _pin.notiz) await widget.store.pinNotiz(_pin.id, text);
    if (_schlagworteGeaendert) await widget.store.pinSchlagworte(_pin.id, _schlagworte);
  }

  static const _neuWert = '\u0000neu';

  Future<void> _schlagwortGewaehlt(Kategorie k, String? wert) async {
    if (wert == _neuWert) {
      final werte = await texteAbfragen(
        context,
        titel: '${k.titel} hinzufügen',
        felder: const ['Name'],
        bestaetigen: 'Hinzufügen',
      );
      if (werte == null) return;
      await widget.schlagworte.hinzufuegen(k, werte[0]);
      wert = werte[0].trim();
    }
    setState(() => _schlagworte[k] = wert);
  }

  Widget _schlagwortFeld(Kategorie k) {
    final aktuell = _schlagworte[k];
    final werte = [...widget.schlagworte.werte(k)];
    if (aktuell != null && !werte.contains(aktuell)) werte.insert(0, aktuell);
    Widget punkt(String w) => k == Kategorie.zustand
        ? Padding(
            padding: const EdgeInsets.only(right: 8),
            child: CircleAvatar(radius: 6, backgroundColor: Color(widget.schlagworte.farbe(w) ?? 0xFF9E9E9E)),
          )
        : const SizedBox.shrink();
    return DropdownButtonFormField<String?>(
      key: ValueKey('schlagwort-${k.spalte}-$aktuell'),
      initialValue: aktuell,
      isExpanded: true,
      decoration: InputDecoration(labelText: k.titel, border: const OutlineInputBorder(), isDense: true),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('–')),
        for (final w in werte)
          DropdownMenuItem<String?>(
            value: w,
            child: Row(
              children: [
                punkt(w),
                Flexible(child: Text(w)),
              ],
            ),
          ),
        const DropdownMenuItem<String?>(
          value: _neuWert,
          child: Text('Neu …', style: TextStyle(fontStyle: FontStyle.italic)),
        ),
      ],
      onChanged: (w) => _schlagwortGewaehlt(k, w),
    );
  }

  Future<void> _speichern() async {
    await _uebernehmen();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _abbrechen() async {
    if (_geaendert || (widget.neu && _fotos.isNotEmpty)) {
      final ok = await bestaetigen(
        context,
        titel: 'Änderungen verwerfen?',
        text: widget.neu
            ? 'Der neue Pin wird mit seinen Fotos wieder entfernt.'
            : 'Blickrichtung und Notiz bleiben wie vorher. ${_neueFotos.isEmpty ? '' : 'Die eben hinzugefügten ${_neueFotos.length} Fotos werden entfernt.'}',
        ja: 'Verwerfen',
      );
      if (!ok) return;
    }
    if (widget.neu) {
      await widget.store.pinLoeschen(_pin.id);
    } else {
      for (final id in _neueFotos) {
        await widget.store.fotoLoeschen(id);
      }
    }
    if (mounted) Navigator.pop(context);
  }

  bool get _ohnePlan => _pin.geschossId == ProjektStore.ohnePlanId;

  Future<void> _aufPlan() async {
    await _uebernehmen();
    if (mounted) Navigator.pop(context, PinAktion.aufPlan);
  }

  Future<void> _vomPlanLoesen() async {
    await _uebernehmen();
    await widget.store.pinZuordnen(_pin.id, ProjektStore.ohnePlanId);
    if (mounted) {
      meldung(context, 'Pin ${_pin.nummer} liegt jetzt unter „Ohne Plan“.');
      Navigator.pop(context);
    }
  }

  Future<void> _verschieben() async {
    await _uebernehmen();
    if (mounted) Navigator.pop(context, PinAktion.verschieben);
  }

  Future<void> _hinzufuegen(Future<List<BildQuelle>> Function() quelle) async {
    final List<BildQuelle> bilder;
    try {
      bilder = await quelle();
    } catch (e) {
      if (mounted) meldung(context, 'Fotos konnten nicht geöffnet werden: $e');
      return;
    }
    if (!mounted || bilder.isEmpty) return;
    final vorher = {for (final f in _fotos) f.id};
    await fotosSpeichern(context, widget.store, _pin.id, bilder);
    await _fotosLaden();
    _neueFotos.addAll(_fotos.map((f) => f.id).where((id) => !vorher.contains(id)));
  }

  Future<void> _fotoOeffnen(int i) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FotoSeite(store: widget.store, fotos: _fotos, start: i),
      ),
    );
    await _fotosLaden();
    _neueFotos.retainAll(_fotos.map((f) => f.id));
  }

  Future<void> _loeschen() async {
    final ok = await bestaetigen(
      context,
      titel: 'Pin ${_pin.nummer} löschen?',
      text: _ohnePlan
          ? 'Der Eintrag und seine ${_fotos.length} Fotos werden entfernt.'
          : 'Der Pin und seine ${_fotos.length} Fotos werden aus dem Plan entfernt.',
    );
    if (!ok) return;
    await widget.store.pinLoeschen(_pin.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _abbrechen();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Pin ${_pin.nummer} · ${widget.geschossName}'),
          actions: [
            PopupMenuButton<String>(
              onSelected: (a) => switch (a) {
                'verschieben' => _verschieben(),
                'aufPlan' => _aufPlan(),
                'loesen' => _vomPlanLoesen(),
                _ => _loeschen(),
              },
              itemBuilder: (_) => [
                if (_ohnePlan)
                  const PopupMenuItem(value: 'aufPlan', child: Text('Auf Plan setzen'))
                else ...[
                  const PopupMenuItem(value: 'verschieben', child: Text('Position ändern')),
                  const PopupMenuItem(value: 'loesen', child: Text('Vom Plan lösen (nach „Ohne Plan“)')),
                ],
                PopupMenuItem(value: 'loeschen', child: Text(_ohnePlan ? 'Eintrag löschen' : 'Pin löschen')),
              ],
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: _abbrechen, child: const Text('Abbrechen')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(onPressed: _speichern, child: const Text('Speichern')),
                ),
              ],
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Fotos (${_fotos.length})', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _fotos.length; i++)
                  InkWell(
                    onTap: () => _fotoOeffnen(i),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(
                        File(widget.store.vorschauPfad(_fotos[i])),
                        width: 110,
                        height: 110,
                        fit: BoxFit.cover,
                        cacheWidth: 240,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (kameraVerfuegbar)
                  FilledButton.icon(
                    onPressed: () => _hinzufuegen(fotoAufnehmen),
                    icon: const Icon(Icons.photo_camera),
                    label: const Text('Foto aufnehmen'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _hinzufuegen(fotosAuswaehlen),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(Platform.isAndroid ? 'Aus Galerie' : 'Fotos hinzufügen'),
                ),
              ],
            ),
            if (_fotos.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Aufgenommen: ${datumZeit(_fotos.first.aufgenommenAm)}'
                '${_fotos.length > 1 ? ' bis ${datumZeit(_fotos.last.aufgenommenAm)}' : ''}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const Divider(height: 32),
            ExpansionTile(
              key: const PageStorageKey('schlagworte'),
              initiallyExpanded: _schlagworteOffen,
              onExpansionChanged: (offen) => _schlagworteOffen = offen,
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text('Schlagworte', style: theme.textTheme.titleMedium),
              subtitle: Text(
                [
                  for (final k in Kategorie.values)
                    if (_schlagworte[k] case final w?) '${k.titel}: $w',
                ].join(' · ').ifEmpty('Keine gewählt'),
              ),
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    final breit = box.maxWidth > 560;
                    final felder = [for (final k in Kategorie.values) _schlagwortFeld(k)];
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final f in felder)
                          SizedBox(width: breit ? (box.maxWidth - 12) / 2 : box.maxWidth, child: f),
                      ],
                    );
                  },
                ),
              ],
            ),
            const Divider(height: 32),
            Text('Blickrichtung: ${richtungText(_richtung)}', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Tippe oder ziehe im Kreis in die Richtung, in die fotografiert wurde.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Center(
              child: RichtungWaehler(
                richtung: _richtung,
                nummer: _pin.nummer,
                geaendert: (g) => setState(() => _richtung = g),
              ),
            ),
            if (_richtung != null)
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _richtung = null),
                  child: const Text('Keine Richtung'),
                ),
              ),
            const Divider(height: 32),
            Text('Notiz', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _notiz,
              onChanged: (_) => setState(() {}),
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'z. B. Riss im Putz, Feuchtigkeit, Leitung unter Putz',
              ),
            ),
            const Divider(height: 32),
            MaengelListe(store: widget.store, pinId: _pin.id),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String ersatz) => isEmpty ? ersatz : this;
}
