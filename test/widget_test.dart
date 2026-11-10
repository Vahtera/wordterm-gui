import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/main.dart';

void main() {
  testWidgets('shows the empty project window', (tester) async {
    await tester.pumpWidget(const WordtermGuiApp());

    expect(find.text('Wordterm'), findsOneWidget);
    expect(find.text('No project open'), findsOneWidget);
  });
}