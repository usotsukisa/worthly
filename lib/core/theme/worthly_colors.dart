import 'package:material_ui/material_ui.dart';

/// Prussian Indigo design tokens (Porcelain Scale light & Midnight Prussian dark).
@immutable
class WorthlyColors extends ThemeExtension<WorthlyColors> {
  const WorthlyColors({
    required this.brand,
    required this.brandStrong,
    required this.brandFg,
    required this.brandSoft,
    required this.brandBorder,
    required this.canvas,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.normal,
    required this.normalSoft,
    required this.worthwhile,
    required this.worthwhileSoft,
    required this.avoidable,
    required this.avoidableSoft,
  });

  final Color brand;
  final Color brandStrong;
  final Color brandFg;
  final Color brandSoft;
  final Color brandBorder;

  final Color canvas;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  final Color normal;
  final Color normalSoft;
  final Color worthwhile;
  final Color worthwhileSoft;
  final Color avoidable;
  final Color avoidableSoft;

  /// Porcelain Scale (Light Mode)
  static const light = WorthlyColors(
    brand: Color(0xFF1E3A5F),
    brandStrong: Color(0xFF152B47),
    brandFg: Color(0xFFF7FAFD),
    brandSoft: Color(0xFFE6EEF7),
    brandBorder: Color(0x2E1E3A5F),
    canvas: Color(0xFFF4F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFE9EEF5),
    border: Color(0x12101B2B),
    borderStrong: Color(0x26101B2B),
    textPrimary: Color(0xFF101B2B),
    textSecondary: Color(0xFF5B6B82),
    textTertiary: Color(0xFF8D9BB0),
    normal: Color(0xFF4A6587),
    normalSoft: Color(0xFFEDF1F6),
    worthwhile: Color(0xFF1B7A68),
    worthwhileSoft: Color(0xFFE4F3EF),
    avoidable: Color(0xFFD1493E),
    avoidableSoft: Color(0xFFFCECEB),
  );

  /// Midnight Prussian (Dark Mode)
  static const dark = WorthlyColors(
    brand: Color(0xFF6EA8E5),
    brandStrong: Color(0xFF2A5284),
    brandFg: Color(0xFFF5F9FF),
    brandSoft: Color(0xFF1A2B42),
    brandBorder: Color(0x426EA8E5),
    canvas: Color(0xFF0D131C),
    surface: Color(0xFF141D2B),
    surfaceSubtle: Color(0xFF1C283B),
    border: Color(0x14EDF2F8),
    borderStrong: Color(0x2BEDF2F8),
    textPrimary: Color(0xFFEDF2F8),
    textSecondary: Color(0xFF8E9FB7),
    textTertiary: Color(0xFF5D6E85),
    normal: Color(0xFF6B8CB4),
    normalSoft: Color(0xFF1E293B),
    worthwhile: Color(0xFF38B29A),
    worthwhileSoft: Color(0xFF142B28),
    avoidable: Color(0xFFEE6B60),
    avoidableSoft: Color(0xFF311B1D),
  );

  @override
  WorthlyColors copyWith({
    Color? brand,
    Color? brandStrong,
    Color? brandFg,
    Color? brandSoft,
    Color? brandBorder,
    Color? canvas,
    Color? surface,
    Color? surfaceSubtle,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? normal,
    Color? normalSoft,
    Color? worthwhile,
    Color? worthwhileSoft,
    Color? avoidable,
    Color? avoidableSoft,
  }) {
    return WorthlyColors(
      brand: brand ?? this.brand,
      brandStrong: brandStrong ?? this.brandStrong,
      brandFg: brandFg ?? this.brandFg,
      brandSoft: brandSoft ?? this.brandSoft,
      brandBorder: brandBorder ?? this.brandBorder,
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      normal: normal ?? this.normal,
      normalSoft: normalSoft ?? this.normalSoft,
      worthwhile: worthwhile ?? this.worthwhile,
      worthwhileSoft: worthwhileSoft ?? this.worthwhileSoft,
      avoidable: avoidable ?? this.avoidable,
      avoidableSoft: avoidableSoft ?? this.avoidableSoft,
    );
  }

  @override
  WorthlyColors lerp(ThemeExtension<WorthlyColors>? other, double t) {
    if (other is! WorthlyColors) return this;
    return WorthlyColors(
      brand: Color.lerp(brand, other.brand, t)!,
      brandStrong: Color.lerp(brandStrong, other.brandStrong, t)!,
      brandFg: Color.lerp(brandFg, other.brandFg, t)!,
      brandSoft: Color.lerp(brandSoft, other.brandSoft, t)!,
      brandBorder: Color.lerp(brandBorder, other.brandBorder, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      normal: Color.lerp(normal, other.normal, t)!,
      normalSoft: Color.lerp(normalSoft, other.normalSoft, t)!,
      worthwhile: Color.lerp(worthwhile, other.worthwhile, t)!,
      worthwhileSoft: Color.lerp(worthwhileSoft, other.worthwhileSoft, t)!,
      avoidable: Color.lerp(avoidable, other.avoidable, t)!,
      avoidableSoft: Color.lerp(avoidableSoft, other.avoidableSoft, t)!,
    );
  }
}

extension WorthlyThemeContext on BuildContext {
  WorthlyColors get colors =>
      Theme.of(this).extension<WorthlyColors>() ?? WorthlyColors.light;
}
