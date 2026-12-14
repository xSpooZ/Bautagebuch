import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'data/ablage.dart';
import 'data/projekt_store.dart';
import 'ui/projekte_seite.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();

  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  }

  final ablage = Ablage(await _wurzelOrdner());
  await ablage.init();
  runApp(BautagebuchApp(ablage: ablage));
}

/// Android: privater App-Speicher. Windows: Dokumente\Bautagebuch.
Future<String> _wurzelOrdner() async {
  if (Platform.isAndroid) {
    return (await getApplicationDocumentsDirectory()).path;
  }
  return p.join((await getApplicationDocumentsDirectory()).path, 'Bautagebuch');
}

class BautagebuchApp extends StatelessWidget {
  const BautagebuchApp({super.key, required this.ablage});

  final Ablage ablage;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bautagebuch',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B4F)),
        useMaterial3: true,
      ),
      home: ProjekteSeite(ablage: ablage),
    );
  }
}
