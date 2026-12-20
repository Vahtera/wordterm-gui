import 'package:flutter/material.dart';

import '../app/version.dart';

class AboutDialog extends StatelessWidget {
  const AboutDialog({this.version = appVersion, this.buildNumber = appBuildNumber, super.key});

  final String version;
  final int buildNumber;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Image.asset('assets/icon/app_icon.png', width: 56, height: 56, filterQuality: FilterQuality.medium),
          const SizedBox(width: 14),
          const Text('Wordterm'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Version: $version  (build $buildNumber)'),
          const SizedBox(height: 8),
          const Text('A writing app for novels and stories, compatible with the Wordterm terminal app.'),
          const SizedBox(height: 16),
          const Text('Features:'),
          const SizedBox(height: 4),
          const Text('• Chapters, nested chapters and scenes'),
          const Text('• Write and edit your scenes'),
          const Text('• Focus mode, fonts, word counts'),
          const Text('• Nextcloud over WebDAV'),
          const Text('• Cross-platform: Linux, macOS, Windows, Android, iOS'),
          const SizedBox(height: 8),
          const Text('License: GNU GPL v3. Bundled fonts: SIL Open Font License 1.1.'),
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