import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Branded Orbit splash screen shown briefly on app launch.
class SplashView extends StatelessWidget {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MandliColors.cream,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Image.asset(
                  'assets/icon/orbit_icon.png',
                  width: 108,
                  height: 108,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Orbit',
                style: MandliTheme.headingStyle(
                  fontSize: 34,
                  color: MandliColors.plum,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                "A friends' fund, kept in the open.",
                style: MandliTheme.bodyStyle(
                  fontSize: 15,
                  color: MandliColors.mutedText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
