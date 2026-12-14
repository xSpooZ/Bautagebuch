import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/projekt_store.dart';
import 'grundriss_import.dart';

/// Zeigt den Grundriss eines Geschosses zum Zoomen und Verschieben.
/// Ab Etappe 2 werden hier Fotos als Pins gesetzt.
class PlanSeite extends StatefulWidget {
  const PlanSeite({super.key, required this.store, required this.geschoss});

  final ProjektStore store;
  final Geschoss geschoss;

  @override
  State<PlanSeite> createState() => _PlanSeiteState();
}

class _PlanSeiteState extends State<PlanSeite> {
  late Geschoss _geschoss = widget.geschoss;
  final _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  Future<void> _ersetzen() async {
    final neu = await grundrissImportieren(context, widget.store, _geschoss);
    if (neu != null && mounted) {
      setState(() => _geschoss = neu);
      _transform.value = Matrix4.identity();
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _geschoss;
    return Scaffold(
      appBar: AppBar(
        title: Text(g.name),
        actions: [
          IconButton(
            tooltip: 'Ansicht zurücksetzen',
            icon: const Icon(Icons.fit_screen),
            onPressed: () => _transform.value = Matrix4.identity(),
          ),
          IconButton(
            tooltip: 'Grundriss ersetzen',
            icon: const Icon(Icons.upload_file),
            onPressed: _ersetzen,
          ),
        ],
      ),
      body: !g.hatPlan
          ? const Center(child: Text('Kein Grundriss vorhanden.'))
          : ColoredBox(
              color: Colors.grey.shade200,
              child: InteractiveViewer(
                transformationController: _transform,
                minScale: 0.5,
                maxScale: 12,
                boundaryMargin: const EdgeInsets.all(200),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: g.planBreite! / g.planHoehe!,
                    child: Image.file(
                      File(widget.store.planPfad(g)),
                      key: ValueKey(g.planDatei),
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
