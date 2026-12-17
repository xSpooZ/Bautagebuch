import 'dart:io';

import 'package:bautagebuch/data/einstellungen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Design wird gespeichert und wieder geladen', () async {
    final tmp = await Directory.systemTemp.createTemp('einst');
    final a = Einstellungen(tmp.path);
    await a.laden();
    expect(a.design.value, ThemeMode.system);
    await a.designSetzen(ThemeMode.dark);

    final b = Einstellungen(tmp.path);
    await b.laden();
    expect(b.design.value, ThemeMode.dark);
    await tmp.delete(recursive: true);
  });

  test('Abgleich- und Exportordner bleiben nach Neustart erhalten', () async {
    final tmp = await Directory.systemTemp.createTemp('einst');
    final a = Einstellungen(tmp.path);
    await a.laden();
    await a.abgleichOrdnerSetzen(r'G:\Meine Ablage\Abgleich');
    await a.exportOrdnerSetzen(r'D:\Fotos');

    final b = Einstellungen(tmp.path);
    await b.laden();
    expect(b.abgleichOrdner.value, r'G:\Meine Ablage\Abgleich');
    expect(b.exportOrdner.value, r'D:\Fotos');
    await tmp.delete(recursive: true);
  });
}
