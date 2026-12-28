import 'package:cupertino_ui/cupertino_ui.dart';
// AI Elements 0.5.1 uses SDK Material; material_ui has different ThemeExtension
// types. Keep this compatibility import local until the library migrates.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as material;
import 'package:flutter_ai_elements/flutter_ai_elements.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../../core/theme/app_theme.dart';

/// The library's Material dependencies stay scoped to the assistant feature.
class AssistantElementsTheme extends StatelessWidget {
  const AssistantElementsTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final background = AppColors.resolve(context, AppColors.background);
    final ink = AppColors.resolve(context, AppColors.ink);
    final brightness = CupertinoTheme.brightnessOf(context);
    final theme = material.ThemeData(
      brightness: brightness,
      fontFamily: AppTypography.family,
      scaffoldBackgroundColor: background,
      colorScheme: material.ColorScheme.fromSeed(
        seedColor: AppColors.resolve(context, AppColors.brandTerracotta),
        brightness: brightness,
        primary: AppColors.resolve(context, AppColors.interactivePrimary),
        surface: AppColors.resolve(context, AppColors.surface),
        onSurface: ink,
      ),
      extensions: [
        AiThemeExtension.fallback().copyWith(
          assistantMessageStyle: AiMessageStyle.bubble,
          userBubbleColor: AppColors.resolve(context, AppColors.tint),
          userTextColor: ink,
          assistantBubbleColor: AppColors.resolve(context, AppColors.surface),
          assistantTextColor: ink,
          accentColor: AppColors.resolve(context, AppColors.interactivePrimary),
          onAccentColor: AppColors.resolve(
            context,
            AppColors.onInteractivePrimary,
          ),
          borderColor: AppColors.resolve(context, AppColors.line),
          errorColor: AppColors.resolve(context, AppColors.error),
          successColor: AppColors.resolve(context, AppColors.success),
          warningColor: AppColors.resolve(context, AppColors.warning),
          codeBackgroundColor: AppColors.resolve(
            context,
            AppColors.brandNavySurface,
          ),
          codeForegroundColor: AppColors.brandCream,
          linkColor: AppColors.resolve(context, AppColors.primary),
          textStyle: AppTypography.body(context),
          codeStyle: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            height: 1.5,
          ),
          maxContentWidth: 680,
          maxBubbleWidthFraction: 1,
          // AssistantMessage owns spacing after the bubble and its actions.
          messageSpacing: 0,
          bubbleRadius: BorderRadius.circular(22),
          loaderColor: AppColors.resolve(context, AppColors.muted),
          motionDuration: AppMotion.resolve(context, AppMotion.regular),
          enableHaptics: false,
        ),
      ],
    );
    return Localizations.override(
      context: context,
      delegates: const [
        // Must match the SDK Material widgets used inside AI Elements 0.5.1.
        // ignore: deprecated_member_use
        GlobalMaterialLocalizations.delegate,
        AiLocalizationsDelegate(
          AiLocalizations(
            copy: 'Sao chép',
            regenerate: 'Thử lại',
            edit: 'Chỉnh sửa',
            readAloud: 'Đọc thành tiếng',
            share: 'Chia sẻ',
            goodResponse: 'Hữu ích',
            badResponse: 'Chưa hữu ích',
            stop: 'Dừng',
            send: 'Gửi',
            close: 'Đóng',
            retry: 'Thử lại',
            newChat: 'Cuộc trò chuyện mới',
            scrollToLatest: 'Đến tin nhắn mới nhất',
            messageHint: 'Nhắn với IterPrep…',
            thinking: 'Đang soạn câu trả lời',
            loading: 'Đang tải',
            you: 'Bạn',
            assistant: 'IterPrep',
            emptyStateTitle: 'Mình có thể giúp gì?',
            showLess: 'Thu gọn',
            moreSources: _moreSources,
            citation: _citation,
          ),
        ),
      ],
      child: material.Theme(
        data: theme,
        child: material.Material(
          color: background,
          child: DefaultTextStyle(
            style: AppTypography.body(context),
            child: child,
          ),
        ),
      ),
    );
  }
}

String _moreSources(int count) => 'Thêm $count nguồn';
String _citation(int number) => 'Nguồn $number';
