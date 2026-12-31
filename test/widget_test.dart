import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mandli/data/repositories/auth_repository.dart';
import 'package:mandli/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Phase 1 flow: sign in, set name, see empty Home, edit name', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = LocalPreviewAuthRepository(prefs: prefs);
    addTearDown(repo.dispose);

    await tester.pumpWidget(
      MandliApp(authRepository: repo, isSupabaseConfigured: false),
    );
    await tester.pumpAndSettle();

    // 1. Welcome / Sign in screen
    expect(find.text('Mandli'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Email me a link'), findsOneWidget);

    // 2. Email sign-in flow
    await tester.tap(find.text('Email me a link'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'riya@example.com');
    await tester.ensureVisible(find.text('Continue with email'));
    await tester.tap(find.text('Continue with email'));
    await tester.pumpAndSettle();

    // 3. Profile name screen
    expect(find.text('Your name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Riya');
    await tester.tap(find.text('Save and continue'));
    await tester.pumpAndSettle();

    // 4. Empty Home screen
    expect(find.text('My funds'), findsOneWidget);
    expect(find.text('No funds yet'), findsOneWidget);
    expect(find.text('Riya'), findsOneWidget);

    // 5. Edit profile name from Home
    await tester.tap(find.text('Riya'));
    await tester.pumpAndSettle();

    expect(find.text('Your name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Riya S.');
    await tester.tap(find.text('Save and continue'));
    await tester.pumpAndSettle();

    expect(find.text('Riya S.'), findsOneWidget);
  });
}
