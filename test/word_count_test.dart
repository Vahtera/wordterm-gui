import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/models/word_count.dart';

void main() {
  test('matches Unicode whitespace word counting', () {
    expect(countWords(' one\u00a0two\u2003three\n'), 3);
    expect(countWords(' \n\t '), 0);
  });
}
