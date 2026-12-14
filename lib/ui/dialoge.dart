import 'package:material_ui/material_ui.dart';

/// Fragt einen oder mehrere Texte ab. Gibt null zurück, wenn abgebrochen wurde.
Future<List<String>?> texteAbfragen(
  BuildContext context, {
  required String titel,
  required List<String> felder,
  List<String>? startwerte,
  String bestaetigen = 'Speichern',
}) {
  final controller = [
    for (var i = 0; i < felder.length; i++)
      TextEditingController(text: startwerte != null && i < startwerte.length ? startwerte[i] : ''),
  ];
  return showDialog<List<String>>(
    context: context,
    builder: (context) {
      void ok() {
        if (controller.first.text.trim().isEmpty) return;
        Navigator.pop(context, [for (final c in controller) c.text.trim()]);
      }

      return AlertDialog(
        title: Text(titel),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < felder.length; i++)
              TextField(
                controller: controller[i],
                autofocus: i == 0,
                decoration: InputDecoration(labelText: felder[i]),
                textInputAction: i == felder.length - 1 ? TextInputAction.done : TextInputAction.next,
                onSubmitted: i == felder.length - 1 ? (_) => ok() : null,
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(onPressed: ok, child: Text(bestaetigen)),
        ],
      );
    },
  );
}

Future<bool> bestaetigen(
  BuildContext context, {
  required String titel,
  required String text,
  String ja = 'Löschen',
}) async {
  final ergebnis = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(titel),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(ja)),
      ],
    ),
  );
  return ergebnis ?? false;
}

void meldung(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
