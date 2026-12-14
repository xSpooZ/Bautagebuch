import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/projekt_store.dart';
import 'dialoge.dart';
import 'format.dart';

/// Vollbildansicht der Fotos eines Pins, mit Wischen und Zoomen.
class FotoSeite extends StatefulWidget {
  const FotoSeite({super.key, required this.store, required this.fotos, required this.start});

  final ProjektStore store;
  final List<Foto> fotos;
  final int start;

  @override
  State<FotoSeite> createState() => _FotoSeiteState();
}

class _FotoSeiteState extends State<FotoSeite> {
  late final _seiten = PageController(initialPage: widget.start);
  late final List<Foto> _fotos = [...widget.fotos];
  late int _index = widget.start;

  @override
  void dispose() {
    _seiten.dispose();
    super.dispose();
  }

  Future<void> _loeschen() async {
    final ok = await bestaetigen(context, titel: 'Foto löschen?', text: 'Das Foto wird aus diesem Pin entfernt.');
    if (!ok) return;
    await widget.store.fotoLoeschen(_fotos[_index].id);
    if (!mounted) return;
    setState(() {
      _fotos.removeAt(_index);
      if (_index >= _fotos.length) _index = _fotos.length - 1;
    });
    if (_fotos.isEmpty) Navigator.pop(context);
  }

  void _blaettern(int richtung) {
    final ziel = _index + richtung;
    if (ziel < 0 || ziel >= _fotos.length) return;
    _seiten.animateToPage(ziel, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    if (_fotos.isEmpty) return const Scaffold();
    final foto = _fotos[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${_fotos.length} · ${datumZeit(foto.aufgenommenAm)}'),
        actions: [
          IconButton(tooltip: 'Foto löschen', icon: const Icon(Icons.delete_outline), onPressed: _loeschen),
        ],
      ),
      body: Stack(
        children: [
          PageView.builder(
            controller: _seiten,
            itemCount: _fotos.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) => InteractiveViewer(
              maxScale: 8,
              child: Center(
                child: Image.file(File(widget.store.fotoPfad(_fotos[i])), fit: BoxFit.contain),
              ),
            ),
          ),
          if (!Platform.isAndroid && _fotos.length > 1) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                iconSize: 40,
                color: Colors.white,
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _blaettern(-1),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                iconSize: 40,
                color: Colors.white,
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _blaettern(1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
