import 'package:bautagebuch/ui/grundriss_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Geschossname aus Dateiname', () {
    expect(geschossNameAusDatei('EG_Grundriss.pdf'), 'EG Grundriss');
    expect(geschossNameAusDatei('1. OG.png'), '1. OG');
    expect(geschossNameAusDatei('Plaene.pdf', seite: 2, seiten: 3), 'Plaene (Seite 2)');
    expect(geschossNameAusDatei('Keller.pdf', seite: 1, seiten: 1), 'Keller');
    expect(geschossNameAusDatei('.png'), '.png');
  });
}
