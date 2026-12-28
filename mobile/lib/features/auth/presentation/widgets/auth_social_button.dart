import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/auth_repository.dart';
import 'auth_colors.dart';

class AuthSocialButton extends StatelessWidget {
  const AuthSocialButton({super.key, required this.provider, this.onPressed});

  final SignInProvider provider;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final google = provider == SignInProvider.google;
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: google
            ? null
            : Border.all(color: AppColors.resolve(context, AppColors.line)),
      ),
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        borderRadius: BorderRadius.circular(999),
        color: google
            ? AuthColors.googleBackground
            : AppColors.resolve(context, AuthColors.secondary),
        disabledColor: google
            ? AuthColors.googleBackground
            : AppColors.resolve(context, AuthColors.secondary),
        onPressed: onPressed,
        child: Opacity(
          opacity: onPressed == null ? 0.45 : 1,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (google)
                // The official 40pt icon has a 20pt mark in its center. Clip the
                // surrounding button chrome without changing the logo artwork.
                SizedBox.square(
                  dimension: 20,
                  child: ClipRect(
                    child: OverflowBox(
                      minWidth: 40,
                      maxWidth: 40,
                      minHeight: 40,
                      maxHeight: 40,
                      child: Image.asset(
                        'assets/auth/google-dark-icon.png',
                        width: 40,
                        height: 40,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                )
              else
                SvgPicture.asset(
                  dark
                      ? 'assets/auth/github-white.svg'
                      : 'assets/auth/github-black.svg',
                  width: 20,
                  height: 20,
                  excludeFromSemantics: true,
                ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  google ? 'Đăng nhập với Google' : 'Đăng nhập với GitHub',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTypography.family,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                    color: google
                        ? AuthColors.googleForeground
                        : AppColors.resolve(context, AuthColors.ink),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
