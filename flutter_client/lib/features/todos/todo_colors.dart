import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../providers/theme.dart';
import '../../widgets/widgets.dart';

class TodoColorPreset {
  const TodoColorPreset(this.hex, this.label);

  final String hex;
  final String label;
}

/// 清单预设颜色（10 个 M3 友好色调，兼容后端 hex 格式）。
const todoColorPresets = <TodoColorPreset>[
  TodoColorPreset('#2196f3', '晴空蓝'),
  TodoColorPreset('#3f51b5', '靛青蓝'),
  TodoColorPreset('#7c4dff', '紫罗兰'),
  TodoColorPreset('#e91e63', '玫瑰粉'),
  TodoColorPreset('#f44336', '珊瑚红'),
  TodoColorPreset('#ff9800', '琥珀橙'),
  TodoColorPreset('#009688', '青碧绿'),
  TodoColorPreset('#4caf50', '草木绿'),
  TodoColorPreset('#795548', '暖咖棕'),
  TodoColorPreset('#607d8b', '岩蓝灰'),
];

const defaultTodoListColor = '#2196f3';

/// 调和清单强调色：深浅色模式下均保持清晰可读；默认灰色回退为主题主色。
Color todoAccentColor(String? hex, ColorScheme scheme) {
  final raw = hex?.trim().toLowerCase();
  if (raw == null || raw.isEmpty || raw == '#9e9e9e') {
    return scheme.primary;
  }
  final parsed = parseHexColor(raw);
  if (parsed == null) return scheme.primary;
  return _harmonizeForBrightness(parsed, scheme.brightness);
}

/// 清单色点展示色（保留灰色清单的辨识度）。
Color todoDotColor(String? hex, ColorScheme scheme) {
  final raw = hex?.trim().toLowerCase();
  if (raw == null || raw.isEmpty) return scheme.outline;
  final parsed = parseHexColor(raw);
  if (parsed == null) return scheme.outline;
  return _harmonizeForBrightness(parsed, scheme.brightness);
}

Color _harmonizeForBrightness(Color color, Brightness brightness) {
  final lum = color.computeLuminance();
  if (brightness == Brightness.dark && lum < 0.16) {
    return Color.lerp(color, Colors.white, 0.28)!;
  }
  if (brightness == Brightness.light && lum > 0.72) {
    return Color.lerp(color, Colors.black, 0.22)!;
  }
  return color;
}

/// 色块上的高对比度前景色（用于勾选图标）。
Color todoContrastColor(Color background) {
  return ThemeData.estimateBrightnessForColor(background) == Brightness.dark
      ? Colors.white
      : Colors.black87;
}

/// 右滑「完成」使用的语义绿色（随深浅色自适应）。
Color todoCompleteBgColor(ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  return Color.lerp(
    scheme.primary,
    dark ? const Color(0xFF2E7D32) : const Color(0xFF388E3C),
    0.72,
  )!;
}

/// 引用资源对应的图标。
IconData todoRefIcon(TodoRef ref) {
  if (ref.type == 'file') {
    return fileKindIcon(fileKindOf(ref.title, ref.mimeType ?? ''));
  }
  if (ref.type == 'bookmark' && ref.bookmarkType != null && ref.bookmarkType != 'url') {
    return typeIcon(ref.bookmarkType!);
  }
  return typeIcon(ref.type);
}

/// 引用资源的类型文案。
String todoRefKindLabel(TodoRef ref) {
  if (ref.type == 'bookmark') {
    return switch (ref.bookmarkType) {
      'note' => '书签 · 笔记',
      'image' => '书签 · 图片',
      'file' => '书签 · 文件',
      _ => '书签',
    };
  }
  return typeLabel(ref.type);
}
