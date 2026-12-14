import 'package:bautagebuch/update/update_pruefer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('version.json wird gelesen', () {
    final u = UpdatePruefer.ausJson({'build': 7, 'apk': 'a', 'zip': 'z'});
    expect(u.build, 7);
    expect(u.apkUrl, 'a');
    expect(u.seite, UpdatePruefer.releaseSeite);
  });
}
