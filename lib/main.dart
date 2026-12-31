import 'package:material_ui/material_ui.dart';
import 'package:mandli/data/repositories/auth_repository.dart';
import 'package:mandli/data/services/supabase_config.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';
import 'package:mandli/ui/features/auth/views/sign_in_view.dart';
import 'package:mandli/ui/features/home/views/empty_home_view.dart';
import 'package:mandli/ui/features/profile/views/profile_name_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  late final AuthRepository authRepository;
  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
    authRepository = SupabaseAuthRepository();
  } else {
    final prefs = await SharedPreferences.getInstance();
    authRepository = LocalPreviewAuthRepository(prefs: prefs);
  }

  runApp(
    MandliApp(
      authRepository: authRepository,
      isSupabaseConfigured: SupabaseConfig.isConfigured,
    ),
  );
}

class MandliApp extends StatefulWidget {
  const MandliApp({
    super.key,
    required this.authRepository,
    required this.isSupabaseConfigured,
  });

  final AuthRepository authRepository;
  final bool isSupabaseConfigured;

  @override
  State<MandliApp> createState() => _MandliAppState();
}

class _MandliAppState extends State<MandliApp> {
  late final AuthViewModel _authViewModel;

  @override
  void initState() {
    super.initState();
    _authViewModel = AuthViewModel(
      authRepository: widget.authRepository,
      isSupabaseConfigured: widget.isSupabaseConfigured,
    );
  }

  @override
  void dispose() {
    _authViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mandli',
      debugShowCheckedModeBanner: false,
      theme: MandliTheme.light(),
      home: ListenableBuilder(
        listenable: _authViewModel,
        builder: (context, _) {
          if (_authViewModel.user == null) {
            return SignInView(viewModel: _authViewModel);
          }
          if (_authViewModel.needsProfileName) {
            return ProfileNameView(viewModel: _authViewModel);
          }
          return EmptyHomeView(viewModel: _authViewModel);
        },
      ),
    );
  }
}
