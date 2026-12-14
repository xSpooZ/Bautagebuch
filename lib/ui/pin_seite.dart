import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/projekt_store.dart';
import 'dialoge.dart';
import 'foto_quellen.dart';
import 'foto_seite.dart';
import 'format.dart';
import 'richtung_waehler.dart';

/// Was die Planansicht nach dem Schließen der Pin-Seite tun soll.
enum PinAktion { verschieben }

/// Details eines Pins: Fotos, Blickrichtung, Notiz.
class PinSeite extends StatefulWidget {
  const PinSeite({super.key, required this.store, required this.pin, required this.geschossName});

  final ProjektStore store;
  final Pin pin;
  final String geschossName;

  @override
  State<PinSeite> createState() => _PinSeiteState();
}

class _PinSeiteState extends State<PinSeite> {
  late Pin _pin = widget.pin;
  List<Foto> _fotos = [];
  late final _notiz = TextEditingController(text: widget.pin.notiz);
  Timer? _notizTimer;

  @override
  void initState() {
    super.initState();
    _fotosLaden();
  }

  @override
  void dispose() {
    _notizSpeichern();
    _notiz.dispose();
    super.dispose();
  }

  Future<void> _fotosLaden() async {
    final liste = await widget.store.fotos(_pin.id);
    if (mounted) setState(() => _fotos = liste);
  }

  void _notizGeaendert(String _) {
    _notizTimer?.cancel();
    _notizTimer = Timer(const Duration(milliseconds: 600), _notizSpeichern);
  }

  void _notizSpeichern() {
    _notizTimer?.cancel();
    final text = _notiz.text.trim();
    if (text != _pin.notiz) {
      widget.store.pinNotiz(_pin.id, text);
      _pin = Pin(
        id: _pin.id,
        geschossId: _pin.geschossId,
        nummer: _pin.nummer,
        x: _pin.x,
        y: _pin.y,
        richtung: _pin.richtung,
        notiz: text,
        erstelltAm: _pin.erstelltAm,
      );
    }
  }

  Future<void> _richtung(double? grad) async {
    await widget.store.pinRichtung(_pin.id, grad);
    final neu = await widget.store.pin(_pin.id);
    if (neu != null && mounted) setState(() => _pin = neu);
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
    await fotosSpeichern(context, widget.store, _pin.id, bilder);
    await _fotosLaden();
  }

  Future<void> _fotoOeffnen(int i) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => FotoSeite(store: widget.store, fotos: _fotos, start: i)),
    );
    await _fotosLaden();
  }

  Future<void> _loeschen() async {
    final ok = await bestaetigen(
      context,
      titel: 'Pin ${_pin.nummer} löschen?',
      text: 'Der Pin und seine ${_fotos.length} Fotos werden aus dem Grundriss entfernt.',
    );
    if (!ok) return;
    await widget.store.pinLoeschen(_pin.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Pin ${_pin.nummer} · ${widget.geschossName}'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (a) => a == 'verschieben' ? Navigator.pop(context, PinAktion.verschieben) : _loeschen(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'verschieben', child: Text('Position ändern')),
              PopupMenuItem(value: 'loeschen', child: Text('Pin löschen')),
            ],
          ),
        ],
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
          Text('Blickrichtung: ${richtungText(_pin.richtung)}', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Tippe oder ziehe im Kreis in die Richtung, in die fotografiert wurde.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Center(child: RichtungWaehler(richtung: _pin.richtung, nummer: _pin.nummer, geaendert: _richtung)),
          if (_pin.richtung != null)
            Center(
              child: TextButton(onPressed: () => _richtung(null), child: const Text('Keine Richtung')),
            ),
          const Divider(height: 32),
          Text('Notiz', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _notiz,
            onChanged: _notizGeaendert,
            minLines: 3,
            maxLines: 8,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'z. B. Riss im Putz, Feuchtigkeit, Leitung unter Putz',
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
