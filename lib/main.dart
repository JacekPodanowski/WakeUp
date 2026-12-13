import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/frame_watch.dart';
import 'core/native.dart';
import 'core/store.dart';
import 'screens/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FrameWatch.install();
  Native.init();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: C.bg,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  final store = Store(await Native.filesDir());
  await store.load();
  runApp(WakeUpApp(store: store));
  unawaited(store.fetchSoothing());
}

class WakeUpApp extends StatelessWidget {
  const WakeUpApp({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'WakeUp',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: HomeScreen(store: store),
  );
}
