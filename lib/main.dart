import 'package:mandli/data/repositories/auth_repository.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/services/supabase_config.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';
import 'package:mandli/ui/features/auth/views/sign_in_view.dart';
import 'package:mandli/ui/features/home/views/home_view.dart';
import 'package:mandli/ui/features/profile/views/profile_name_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  late final AuthRepository authRepository;
  late final FundRepository fundRepository;

  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
    authRepository = SupabaseAuthRepository();
    fundRepository = SupabaseFundRepository();
  } else {
    final prefs = await SharedPreferences.getInstance();
    authRepository = LocalPreviewAuthRepository(prefs: prefs);
    fundRepository = LocalPreviewFundRepository(
      currentUserIdProvider: () => authRepository.currentUser?.id ?? '',
      currentUserNameProvider: () =>
          authRepository.currentUser?.displayName ?? '',
    );
  }

  runApp(
    MandliApp(
      authRepository: authRepository,
      fundRepository: fundRepository,
      isSupabaseConfigured: SupabaseConfig.isConfigured,
    ),
  );
}

class MandliApp extends StatefulWidget {
  const MandliApp({
    super.key,
    required this.authRepository,
    this.fundRepository,
    required this.isSupabaseConfigured,
  });

  final AuthRepository authRepository;
  final FundRepository? fundRepository;
  final bool isSupabaseConfigured;

  @override
  State<MandliApp> createState() => _MandliAppState();
}

class _MandliAppState extends State<MandliApp> {
  late final AuthViewModel _authViewModel;
  late final FundRepository _fundRepository;

  @override
  void initState() {
    super.initState();
    _authViewModel = AuthViewModel(
      authRepository: widget.authRepository,
      isSupabaseConfigured: widget.isSupabaseConfigured,
    );
    _fundRepository = widget.fundRepository ??
        LocalPreviewFundRepository(
          currentUserIdProvider: () => _authViewModel.user?.id ?? '',
          currentUserNameProvider: () =>
              _authViewModel.user?.displayName ?? '',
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
          return HomeView(
            authViewModel: _authViewModel,
            fundRepository: _fundRepository,
          );
        },
      ),
    );
  }
}
