import 'package:material_ui/material_ui.dart';

class AboutDialog extends StatelessWidget {
  const AboutDialog({this.version = '0.1.0', super.key});

  final String version;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Wordterm'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Version: $version'),
          const SizedBox(height: 8),
          const Text('A writing app for novels and stories, compatible with the Wordterm terminal app.'),
          const SizedBox(height: 16),
          const Text('Features:'),
          const SizedBox(height: 4),
          const Text('• Chapters, nested chapters and scenes'),
          const Text('• Write and edit your scenes'),
          const Text('• Track word counts'),
          const Text('• Cross-platform: Linux, macOS, Windows, Android, iOS'),
          const SizedBox(height: 8),
          const Text('License: GNU GPL v3'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}