import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_ring.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Welcome & Sign-in screen with in-app Email/Password auth + Google Sign-In.
class SignInView extends StatefulWidget {
  const SignInView({super.key, required this.viewModel});

  final AuthViewModel viewModel;

  @override
  State<SignInView> createState() => _SignInViewState();
}

class _SignInViewState extends State<SignInView> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _showEmailForm = false;
  bool _isSignUp = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submitEmailPassword(AuthViewModel vm) {
    if (_isSignUp) {
      vm.signUpWithPassword(_emailController.text, _passwordController.text);
    } else {
      vm.signInWithPassword(_emailController.text, _passwordController.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              child: ListenableBuilder(
                listenable: widget.viewModel,
                builder: (context, _) {
                  final vm = widget.viewModel;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const SizedBox(height: 12),
                      Text(
                        'Orbit',
                        style: MandliTheme.headingStyle(
                          fontSize: 34,
                          color: MandliColors.plum,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "A friends' fund, kept in the open.",
                        textAlign: TextAlign.center,
                        style: MandliTheme.bodyStyle(
                          fontSize: 16,
                          color: MandliColors.mutedText,
                        ),
                      ),
                      const SizedBox(height: 24),
                      const MandliRing(
                        size: 140,
                        strokeWidth: 16,
                        totalSegments: 10,
                        paidSegments: 4,
                        dueSegments: 1,
                      ),
                      const SizedBox(height: 28),
                      if (!vm.isSupabaseConfigured) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: MandliColors.marigold.withValues(
                              alpha: 0.14,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline,
                                size: 20,
                                color: MandliColors.amber,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Preview mode: Supabase keys are not set yet. Sign-in is saved locally on this device.',
                                  style: MandliTheme.bodyStyle(
                                    fontSize: 14,
                                    color: MandliColors.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],
                      if (vm.errorMessage != null) ...[
                        _StatusBanner(
                          icon: Icons.error_outline,
                          color: MandliColors.red,
                          text: vm.errorMessage!,
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (vm.magicLinkSent) ...[
                        _StatusBanner(
                          icon: Icons.mark_email_read_outlined,
                          color: MandliColors.jade,
                          text:
                              'Check your inbox for a sign-in link sent to ${_emailController.text.trim()}.',
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (!_showEmailForm) ...[
                        MandliPillButton(
                          label: 'Sign in with Email',
                          backgroundColor: MandliColors.plum,
                          foregroundColor: MandliColors.surface,
                          icon: Icons.mail_outline_rounded,
                          isLoading: vm.isBusy,
                          onPressed: () {
                            vm.clearError();
                            setState(() => _showEmailForm = true);
                          },
                        ),
                        const SizedBox(height: 12),
                        MandliPillButton(
                          label: 'Continue with Google',
                          backgroundColor: MandliColors.ink,
                          foregroundColor: MandliColors.surface,
                          icon: Icons.login_rounded,
                          isLoading: vm.isBusy,
                          onPressed: vm.signInWithGoogle,
                        ),
                      ] else ...[
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: false, label: Text('Sign in')),
                            ButtonSegment(
                              value: true,
                              label: Text('Create account'),
                            ),
                          ],
                          selected: {_isSignUp},
                          onSelectionChanged: (v) {
                            vm.clearError();
                            setState(() => _isSignUp = v.first);
                          },
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Email address',
                            hintText: 'you@example.com',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _passwordController,
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submitEmailPassword(vm),
                          decoration: const InputDecoration(
                            labelText: 'Password',
                            hintText: 'At least 6 characters',
                          ),
                        ),
                        const SizedBox(height: 16),
                        MandliPillButton(
                          label: _isSignUp ? 'Create account' : 'Sign in',
                          backgroundColor: MandliColors.plum,
                          foregroundColor: MandliColors.surface,
                          isLoading: vm.isBusy,
                          onPressed: () => _submitEmailPassword(vm),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: () {
                            vm.clearError();
                            setState(() => _showEmailForm = false);
                          },
                          child: Text(
                            'Back',
                            style: MandliTheme.bodyStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: MandliColors.plum,
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: MandliTheme.bodyStyle(fontSize: 15, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
