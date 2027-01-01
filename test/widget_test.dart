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
    expect(find.text('Orbit'), findsOneWidget);
    expect(find.text('Sign in with Email'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);

    // 2. In-app Email + Password sign-in flow
    await tester.tap(find.text('Sign in with Email'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'riya@example.com');
    await tester.enterText(fields.at(1), 'secret123');
    await tester.ensureVisible(find.text('Sign in').last);
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    // 3. Profile name screen
    expect(find.text('Your name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Riya');
    await tester.tap(find.text('Save and continue'));
    await tester.pumpAndSettle();

    // 4. Empty Home screen
    expect(find.text('My funds'), findsOneWidget);
    expect(find.text('No funds yet'), findsOneWidget);
    expect(find.byTooltip('Riya'), findsOneWidget);

    // 5. Open Account page from Home and edit profile name
    await tester.tap(find.byTooltip('Riya'));
    await tester.pumpAndSettle();

    expect(find.text('Account'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Riya S.');
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byTooltip('Riya S.'), findsOneWidget);
  });
}
