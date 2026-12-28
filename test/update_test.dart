import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/update.dart';

void main() {
  final asset = {
    'name': 'NeuroScale-0.7.5-arm64-test.apk',
    'browser_download_url': 'https://github.com/World-Homeostasis/NeuroScale/releases/download/v0.7.5%2B11/NeuroScale-0.7.5-arm64-test.apk',
    'state': 'uploaded',
    'size': 123,
    'digest': 'sha256:${'a' * 64}',
  };
  final release = {
    'tag_name': 'v0.7.5+11',
    'draft': false,
    'prerelease': true,
    'assets': [asset],
  };
  test('识别内测版本，跳过草稿和旧包', () {
    expect(newestRelease([release], 10)?.code, 11);
    expect(newestRelease([release], 11), isNull);
    expect(newestRelease([release], 12), isNull);
    expect(
      newestRelease([
        {...release, 'draft': true},
      ], 10),
      isNull,
    );
  });
  test('仅匹配当前构建号的同源补丁', () {
    const name = 'NeuroScale-0.7.5-from-10.nsd';
    final patch = {
      ...asset,
      'name': name,
      'size': 80,
      'browser_download_url':
          'https://github.com/World-Homeostasis/NeuroScale/releases/download/v0.7.5%2B11/$name',
    };
    final feed = [
      {
        ...release,
        'assets': [patch, asset],
      },
    ];
    expect(newestRelease(feed, 10)!.patch?.size, 80);
    expect(newestRelease(feed, 9)!.patch, isNull);
    patch['browser_download_url'] = 'https://example.com/$name';
    expect(newestRelease(feed, 10)!.patch, isNull);
  });
  test('拒绝地址替换、无效校验值和超大包', () {
    for (final bad in [
      {'browser_download_url': 'https://example.com/a.apk'},
      {'size': 999999999},
      {'digest': 'sha256:123'},
    ]) {
      expect(
        () => newestRelease([
          {
            ...release,
            'assets': [
              {...asset, ...bad},
            ],
          },
        ], 10),
        throwsFormatException,
      );
    }
  });
  testWidgets('进入更新入口不触发检查', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: UpdateTile())),
    );
    await tester.pumpAndSettle();
    expect(find.text('检查并下载更新'), findsOneWidget);
    expect(find.textContaining('仅点击时联网'), findsOneWidget);
  });
  if (const bool.fromEnvironment('FEED')) {
    test('真实发布数据', () {
      final data = jsonDecode(File('../public.json').readAsStringSync());
      expect(newestRelease(data, 9)?.code, greaterThanOrEqualTo(10));
    });
  }
}
