import 'package:flutter_test/flutter_test.dart';
import 'package:noura/main.dart';

void main() {
  testWidgets('shows the project foundation placeholder', (tester) async {
    await tester.pumpWidget(const NouraApp());

    expect(find.text('NOURA'), findsOneWidget);
    expect(find.text('Project foundation ready'), findsOneWidget);
  });
}
