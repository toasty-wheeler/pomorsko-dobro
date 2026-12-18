import 'package:material_ui/material_ui.dart';

import 'ui/map_screen.dart';

void main() => runApp(const PomorskoDobroApp());

class PomorskoDobroApp extends StatelessWidget {
  const PomorskoDobroApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF0B5C8C));
    return MaterialApp(
      title: 'Pomorsko dobro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B5C8C),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const MapScreen(),
    );
  }
}
