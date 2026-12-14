import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'data/ablage.dart';
import 'data/projekt_store.dart';
import 'sync/abgleich_server.dart';
import 'sync/kopplung.dart';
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

  // Am PC wartet das Programm im WLAN auf das Handy.
  AbgleichServer? server;
  PcKopplung? kopplung;
  if (!Platform.isAndroid) {
    kopplung = await PcKopplung.laden(ablage.wurzel);
    server = AbgleichServer(
      ablage,
      kopplung,
      nachAbgleich: (_) =>
          meldungen.currentState?.showSnackBar(const SnackBar(content: Text('Abgleich mit dem Handy abgeschlossen.'))),
    );
    await server.starten();
  }
  runApp(BautagebuchApp(ablage: ablage, server: server, kopplung: kopplung));
}

/// Android: privater App-Speicher. Windows: Dokumente\Bautagebuch.
Future<String> _wurzelOrdner() async {
  if (Platform.isAndroid) {
    return (await getApplicationDocumentsDirectory()).path;
  }
  return p.join((await getApplicationDocumentsDirectory()).path, 'Bautagebuch');
}

/// Für Meldungen, die nicht von einer bestimmten Seite kommen (z. B. Abgleich am PC).
final meldungen = GlobalKey<ScaffoldMessengerState>();

class BautagebuchApp extends StatelessWidget {
  const BautagebuchApp({super.key, required this.ablage, this.server, this.kopplung});

  final Ablage ablage;
  final AbgleichServer? server;
  final PcKopplung? kopplung;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bautagebuch',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: meldungen,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B4F)), useMaterial3: true),
      home: ProjekteSeite(ablage: ablage, server: server, kopplung: kopplung),
    );
  }
}
