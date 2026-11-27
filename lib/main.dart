import 'package:flutter/material.dart';

void main() {
  runApp(const ArcanaApp());
}

/// Root application placeholder for Phase 1. Full Figma-matched UI shell is
/// implemented in Phase 2.
class ArcanaApp extends StatelessWidget {
  const ArcanaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arcana',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF000000),
        fontFamily: 'Outfit',
      ),
      home: const Scaffold(
        body: Center(
          child: Text('Arcana Vault Core'),
        ),
      ),
    );
  }
}
