import 'package:flutter/material.dart';

import 'chat_screen.dart';
import 'claude_client.dart';

// Passed at run time, never committed:
//   flutter run --dart-define=ANTHROPIC_API_KEY=sk-ant-...
const _apiKey = String.fromEnvironment('ANTHROPIC_API_KEY');
const _model = String.fromEnvironment(
  'CLAUDE_MODEL',
  defaultValue: 'claude-opus-5-5',
);

void main() {
  runApp(const ClaudeChatApp());
}

class ClaudeChatApp extends StatelessWidget {
  const ClaudeChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Claude Chat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFD97757),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFFD97757),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: _apiKey.isEmpty
          ? const _MissingKeyScreen()
          : ChatScreen(
              client: ClaudeClient(apiKey: _apiKey, model: _model),
            ),
    );
  }
}

class _MissingKeyScreen extends StatelessWidget {
  const _MissingKeyScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No API key.\n\nRun the app with:\n'
            'flutter run --dart-define=ANTHROPIC_API_KEY=your-key',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
