import 'package:flutter/material.dart';

import 'pages/note_home_page.dart';

class SafeNotepadApp extends StatefulWidget {
  const SafeNotepadApp({super.key});

  @override
  State<SafeNotepadApp> createState() => _SafeNotepadAppState();
}

class _SafeNotepadAppState extends State<SafeNotepadApp> {
  Color _primaryColor = Colors.indigo; // default color

  void updateThemeColor(Color newColor) {
    setState(() {
      _primaryColor = newColor;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Safe Notepad',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: createMaterialColor(_primaryColor),
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.grey[100],
        appBarTheme: AppBarTheme(
          backgroundColor: _primaryColor,
          elevation: 4,
          titleTextStyle: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
          iconTheme: const IconThemeData(color: Colors.white),
        ),
      ),
      home: NoteHomePage(onThemeColorChanged: updateThemeColor),
    );
  }

  // Helper to create MaterialColor from Color
  MaterialColor createMaterialColor(Color color) {
    List<double> strengths = <double>[.05];
    final Map<int, Color> swatch = {};
    final int r = color.red, g = color.green, b = color.blue;

    for (int i = 1; i < 10; i++) {
      strengths.add(0.1 * i);
    }

    for (var strength in strengths) {
      final double ds = 0.5 - strength;
      swatch[(strength * 1000).round()] = Color.fromRGBO(
        r + ((ds < 0 ? r : (255 - r)) * ds).round(),
        g + ((ds < 0 ? g : (255 - g)) * ds).round(),
        b + ((ds < 0 ? b : (255 - b)) * ds).round(),
        1,
      );
    }
    return MaterialColor(color.value, swatch);
  }
}
