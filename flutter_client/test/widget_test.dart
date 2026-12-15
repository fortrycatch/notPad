import 'package:flutter/material.dart';
import 'package:flutter_client/app.dart';
import 'package:flutter_client/core/format.dart';
import 'package:flutter_client/core/media.dart';
import 'package:flutter_client/features/home/capture_logic.dart';
import 'package:flutter_client/providers/theme.dart';
import 'package:flutter_client/widgets/common.dart';
import 'package:flutter_client/widgets/file_visuals.dart';
import 'package:flutter_client/widgets/markdown_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('plainTextOf', () {
    test('strips inline Markdown without injecting awkward CJK spaces', () {
      expect(plainTextOf('让手机端体验**优于 Web 端**：'), '让手机端体验优于 Web 端：');
      expect(plainTextOf('## 目标\n- [x] `代码` 与 *斜体*'), '目标 代码 与 斜体');
      expect(plainTextOf('见 [Material 3](https://m3.material.io)'), '见 Material 3');
    });
  });

  group('extractMarkdownHeadings', () {
    test('extracts h1-h3 and ignores headings inside fenced code blocks', () {
      const md = '''
# 一级标题
正文内容
## 二级标题
```dart
# 这不是标题
void main() {}
```
### 三级标题
```mermaid
graph TD
```
''';
      final headings = extractMarkdownHeadings(md);
      expect(headings.length, 3);
      expect(headings[0].level, 1);
      expect(headings[0].text, '一级标题');
      expect(headings[1].level, 2);
      expect(headings[1].text, '二级标题');
      expect(headings[2].level, 3);
      expect(headings[2].text, '三级标题');
    });
  });

  group('capture_logic', () {
    test('detects pure URL vs text with URL', () {
      expect(isPureUrl('https://flutter.dev/docs'), isTrue);
      expect(isPureUrl('看看这个 https://flutter.dev/docs'), isFalse);
      expect(detectUrl('参考 https://m3.material.io/!'), 'https://m3.material.io/');
    });

    test('splits single-line murmur vs multi-line note', () {
      final murmur = splitCaptureText('买咖啡豆');
      expect(murmur.title, '买咖啡豆');
      expect(murmur.body, isEmpty);

      final multi = splitCaptureText('标题行\n第一段\n第二段');
      expect(multi.title, '标题行');
      expect(multi.body, '第一段\n第二段');
    });
  });

  group('media & visuals', () {
    test('thumbnailUrl skips external hosts and signed OSS URLs', () {
      setMediaHost('https://monika.jkloli.net');
      expect(
        thumbnailUrl('image_bed/a.jpg', width: 480),
        'https://monika.jkloli.net/image_bed/a.jpg?x-oss-process=image/resize,w_480',
      );
      const signed = 'https://monika.jkloli.net/file/a.jpg?OSSAccessKeyId=x&Signature=y';
      expect(thumbnailUrl(signed, width: 480), signed);
      const external = 'https://example.com/a.jpg';
      expect(thumbnailUrl(external, width: 480), external);
    });

    test('fileKindOf & formatBytes & parseHexColor', () {
      expect(fileKindOf('spec.pdf'), FileKind.pdf);
      expect(fileKindOf('main.dart'), FileKind.code);
      expect(fileKindOf('archive.zip'), FileKind.archive);
      expect(formatBytes(1536), '1.5 KB');
      expect(parseHexColor('#ff9edd'), const Color(0xFFFF9EDD));
      expect(parseHexColor('invalid'), isNull);
    });
  });

  group('theme', () {
    test('builds light and dark Material 3 themes without throwing', () {
      final light = buildAppTheme(defaultPrimaryColor, Brightness.light);
      final dark = buildAppTheme(const Color(0xFF00A1D6), Brightness.dark);
      expect(light.useMaterial3, isTrue);
      expect(dark.brightness, Brightness.dark);
      expect(light.appBarTheme.titleTextStyle, isNull);
    });
  });
}
