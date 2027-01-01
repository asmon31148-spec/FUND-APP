import 'package:flutter/services.dart';
import 'package:mandli/data/repositories/auth_repository.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/data/repositories/protection_repository.dart';
import 'package:mandli/data/services/supabase_config.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';
import 'package:mandli/ui/features/auth/views/sign_in_view.dart';
import 'package:mandli/ui/features/auth/views/splash_view.dart';
import 'package:mandli/ui/features/home/views/home_view.dart';
import 'package:mandli/ui/features/profile/views/profile_name_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
  );

  late final AuthRepository authRepository;
  late final FundRepository fundRepository;
  late final LedgerRepository ledgerRepository;
  late final ProtectionRepository protectionRepository;

  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
    authRepository = SupabaseAuthRepository();
    fundRepository = SupabaseFundRepository();
    ledgerRepository = SupabaseLedgerRepository(fundRepository: fundRepository);
    protectionRepository = SupabaseProtectionRepository(
      fundRepository: fundRepository,
    );
  } else {
    final prefs = await SharedPreferences.getInstance();
    authRepository = LocalPreviewAuthRepository(prefs: prefs);
    final previewFundRepo = LocalPreviewFundRepository(
      currentUserIdProvider: () => authRepository.currentUser?.id ?? '',
      currentUserNameProvider: () =>
          authRepository.currentUser?.displayName ?? '',
    );
    final previewLedgerRepo = LocalPreviewLedgerRepository(
      fundRepository: previewFundRepo,
      currentUserIdProvider: () => authRepository.currentUser?.id ?? '',
    );
    fundRepository = previewFundRepo;
    ledgerRepository = previewLedgerRepo;
    protectionRepository = LocalPreviewProtectionRepository(
      fundRepository: previewFundRepo,
      ledgerRepository: previewLedgerRepo,
      currentUserIdProvider: () => authRepository.currentUser?.id ?? '',
    );
  }

  runApp(
    MandliApp(
      authRepository: authRepository,
      fundRepository: fundRepository,
      ledgerRepository: ledgerRepository,
      protectionRepository: protectionRepository,
      isSupabaseConfigured: SupabaseConfig.isConfigured,
      showSplash: true,
    ),
  );
}

class MandliApp extends StatefulWidget {
  const MandliApp({
    super.key,
    required this.authRepository,
    this.fundRepository,
    this.ledgerRepository,
    this.protectionRepository,
    required this.isSupabaseConfigured,
    this.showSplash = false,
  });

  final AuthRepository authRepository;
  final FundRepository? fundRepository;
  final LedgerRepository? ledgerRepository;
  final ProtectionRepository? protectionRepository;
  final bool isSupabaseConfigured;
  final bool showSplash;

  @override
  State<MandliApp> createState() => _MandliAppState();
}

class _MandliAppState extends State<MandliApp> {
  late final AuthViewModel _authViewModel;
  late final FundRepository _fundRepository;
  late final LedgerRepository _ledgerRepository;
  late final ProtectionRepository _protectionRepository;
  late bool _showingSplash;

  @override
  void initState() {
    super.initState();
    _showingSplash = widget.showSplash;
    if (_showingSplash) {
      Future<void>.delayed(const Duration(milliseconds: 1650), () {
        if (mounted) setState(() => _showingSplash = false);
      });
    }
    _authViewModel = AuthViewModel(
      authRepository: widget.authRepository,
      isSupabaseConfigured: widget.isSupabaseConfigured,
    );
    final previewFundRepo = LocalPreviewFundRepository(
      currentUserIdProvider: () => _authViewModel.user?.id ?? '',
      currentUserNameProvider: () => _authViewModel.user?.displayName ?? '',
    );
    final previewLedgerRepo = LocalPreviewLedgerRepository(
      fundRepository: previewFundRepo,
      currentUserIdProvider: () => _authViewModel.user?.id ?? '',
    );
    _fundRepository = widget.fundRepository ?? previewFundRepo;
    _ledgerRepository = widget.ledgerRepository ?? previewLedgerRepo;
    _protectionRepository =
        widget.protectionRepository ??
        LocalPreviewProtectionRepository(
          fundRepository: previewFundRepo,
          ledgerRepository: previewLedgerRepo,
          currentUserIdProvider: () => _authViewModel.user?.id ?? '',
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
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: MandliTheme.light(),
      builder: (context, child) {
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: _showingSplash
          ? const SplashView()
          : ListenableBuilder(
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
                  ledgerRepository: _ledgerRepository,
                  protectionRepository: _protectionRepository,
                );
              },
            ),
    );
  }
}
