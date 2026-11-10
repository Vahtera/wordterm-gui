import 'package:flutter/material.dart';

void main() {
  runApp(const WordtermGuiApp());
}

class WordtermGuiApp extends StatelessWidget {
  const WordtermGuiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wordterm',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF52645A)),
        useMaterial3: true,
      ),
      home: const _EmptyProjectScreen(),
    );
  }
}

class _EmptyProjectScreen extends StatelessWidget {
  const _EmptyProjectScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Wordterm')),
      body: const Center(child: Text('No project open')),
    );
  }
}