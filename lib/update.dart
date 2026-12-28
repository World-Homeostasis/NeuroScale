// 应用更新由用户触发。发布清单与量表订阅独立，最终安装交给 Android。
import 'dart:convert';
import 'dart:io';

import 'update_transfer.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'components.dart';
import 'registry.dart';

const _repo = 'World-Homeostasis/NeuroScale';
const _channel = MethodChannel('neuroscale/update');
typedef Release = ({
  String version,
  int code,
  String url,
  int size,
  String hash,
  Payload? patch,
});

Release? newestRelease(List releases, int installed) {
  Release? best;
  for (final r in releases) {
    if (r['draft'] != false) continue;
    final tag = r['tag_name'] as String;
    final m = RegExp(r'^v(\d+\.\d+\.\d+)\+(\d+)$').firstMatch(tag);
    if (m == null) continue;
    final code = int.parse(m[2]!);
    if (code <= (best?.code ?? installed)) continue;
    final version = m[1]!;
    final name = 'NeuroScale-$version-arm64-test.apk';
    for (final a in r['assets']) {
      if (a['name'] != name || a['state'] != 'uploaded') continue;
      final url = a['browser_download_url'] as String;
      final expected = 'https://github.com/$_repo/releases/download/$tag/$name';
      final digest = a['digest'] ?? '';
      final size = a['size'] as int;
      if (url.replaceAll('%2B', '+') != expected ||
          !RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest) ||
          size < 1 ||
          size > 150 * 1024 * 1024) {
        throw const FormatException('发布信息校验失败');
      }
      Payload? patch;
      // 补丁按当前构建号匹配。没有匹配补丁时仍保留完整 APK 的更新路径。
      final patchName = 'NeuroScale-$version-from-$installed.nsd';
      for (final item in r['assets']) {
        if (item['state'] != 'uploaded' || item['name'] != patchName) continue;
        final link = item['browser_download_url'],
            sum = item['digest'],
            length = item['size'];
        if (link is String &&
            link.replaceAll('%2B', '+') ==
                'https://github.com/$_repo/releases/download/$tag/$patchName' &&
            sum is String &&
            RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(sum) &&
            length is int &&
            length > 0 &&
            length < size) {
          patch = (url: link, size: length, hash: sum.substring(7));
        }
      }
      best = (
        patch: patch,
        version: version,
        code: code,
        url: url,
        size: size,
        hash: digest.substring(7) as String,
      );
    }
  }
  return best;
}

Future<HttpClientResponse> _get(
  HttpClient client,
  Uri uri, {
  int? offset,
}) async {
  for (var i = 0; i < 5; i++) {
    if (uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        !const {
          'api.github.com',
          'raw.githubusercontent.com',
          'github.com',
          'release-assets.githubusercontent.com',
          'objects.githubusercontent.com',
        }.contains(uri.host)) {
      throw const FormatException('下载地址异常');
    }
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 15));
    req.followRedirects = false;
    if (offset != null) {
      req.headers.set('Accept-Encoding', 'identity');
      if (offset > 0) req.headers.set('Range', 'bytes=$offset-');
    }
    final res = await req.close().timeout(const Duration(seconds: 25));
    if (res.statusCode == 200 || (offset != null && res.statusCode == 206)) {
      return res;
    }
    if (!res.isRedirect) throw HttpException('HTTP ${res.statusCode}');
    uri = uri.resolve(res.headers.value('location')!);
    await res.drain<void>().timeout(const Duration(seconds: 10));
  }
  throw const FormatException('重定向过多');
}

class UpdateTile extends StatefulWidget {
  const UpdateTile({super.key});
  @override
  State<UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<UpdateTile> {
  String status = 'v$appVersion · 仅点击时联网检查并下载';
  bool busy = false, paused = false, downloading = false;
  double? fraction;
  static bool running = false;
  bool get stopped => paused || !mounted;
  void pause() {
    setState(() {
      paused = true;
      status = '正在暂停…';
    });
    client?.close(force: true);
  }

  String amount(int n) => n < 1048576
      ? '${(n / 1024).toStringAsFixed(1)} KB'
      : '${(n / 1048576).toStringAsFixed(2)} MB';

  Release? ready;
  HttpClient? client;
  @override
  void dispose() {
    client?.close(force: true);
    super.dispose();
  }

  void show(String value) {
    if (mounted) setState(() => status = value);
  }

  Future<void> update() async {
    if (busy || running) return;
    running = true;
    paused = false;
    fraction = null;
    setState(() => busy = true);
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
      final apk = File('${dir.path}/update.apk');
      if (ready == null ||
          !await matchesPayload(apk, (
            url: ready!.url,
            size: ready!.size,
            hash: ready!.hash,
          ))) {
        ready = null;
        show('正在检查 GitHub 版本…');
        final code = (await _channel.invokeMethod<int>('build'))!;
        if (!mounted) return;
        final http = client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 12)
          ..userAgent = 'NeuroScale/$appVersion';
        HttpClientResponse res;
        try {
          res = await _get(
            http,
            Uri.https('raw.githubusercontent.com', '/$_repo/main/update.json'),
          );
        } on IOException {
          res = await _get(
            http,
            Uri.https('api.github.com', '/repos/$_repo/releases', {
              'per_page': '30',
            }),
          );
        }
        final bytes = <int>[];
        await for (final block in res.timeout(const Duration(seconds: 20))) {
          if (bytes.length + block.length > 4 * 1024 * 1024) {
            throw const FormatException('版本目录过大');
          }
          bytes.addAll(block);
        }
        final release = newestRelease(jsonDecode(utf8.decode(bytes)), code);
        if (release == null) {
          if (await apk.exists()) await apk.delete();
          show('v$appVersion · 已是最新版本');
          return;
        }
        if (!mounted) return;
        final full = (url: release.url, size: release.size, hash: release.hash);
        var failedPatch = false;
        await prepareUpdate(
          dir: dir,
          full: full,
          patch: release.patch,
          stopped: () => stopped,
          fallback: () {
            failedPatch = true;
            show('补丁不可用，改下完整包');
          },
          apply: () async {
            fraction = null;
            downloading = false;
            show('正在合成并验证 v${release.version}…');
            await _channel.invokeMethod<bool>('patch', {'size': release.size});
          },
          fetch: (part, asset) async {
            if (stopped) throw const Paused();
            downloading = true;
            final label = asset == full
                ? (failedPatch ? '改下完整包' : '完整包')
                : '增量包';
            show('$label · ${amount(asset.size)}');
            await downloadPayload(
              part,
              asset,
              stopped: () => stopped,
              request: (offset) async {
                final response = await _get(
                  http,
                  Uri.parse(asset.url),
                  offset: offset,
                );
                return (
                  status: response.statusCode,
                  range: response.headers.value('content-range'),
                  data: response,
                );
              },
              progress: (n, speed) {
                fraction = n / asset.size;
                show(
                  '$label ${n * 100 ~/ asset.size}% · ${amount(n)} / ${amount(asset.size)} · ${amount(speed)}/s',
                );
              },
              retry: (n) => show('网络中断，正在重试 $n/3'),
            );
          },
        );
        if (stopped) throw const Paused();
        ready = release;
      }
      if (!mounted) return;
      downloading = false;
      fraction = null;
      show('正在打开系统安装器…');
      final ok = await _channel.invokeMethod<bool>('install', {
        'code': ready!.code,
        'version': ready!.version,
      });
      show(ok == true ? '已打开系统安装器，取消后可点此重试' : '请允许此来源安装应用，返回后点此继续');
    } on Paused {
      show('已暂停 · 点此继续下载');
    } on PlatformException catch (e) {
      ready = null;
      show(e.code == 'invalid' ? '包名、版本或签名不匹配，已停止安装' : '无法打开系统安装器，请检查安装权限');
    } on FormatException {
      ready = null;
      show('更新文件异常，已停止安装。点此重新检查');
    } catch (_) {
      show(paused ? '已暂停 · 点此继续下载' : '更新中断，点此重试并继续下载');
    } finally {
      client?.close(force: true);
      client = null;
      running = false;
      downloading = false;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SurfaceGroup(
    children: [
      ListTile(
        leading: const Mark(Icons.system_update_rounded, size: 36),
        title: Text(
          paused
              ? '继续下载'
              : ready == null
              ? '检查并下载更新'
              : '安装 v${ready!.version}',
        ),
        subtitle: Text(status),
        trailing: busy && downloading
            ? IconButton(
                tooltip: '暂停下载',
                icon: const Icon(Icons.pause_circle_outline),
                onPressed: paused ? null : pause,
              )
            : busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right_rounded),
        onTap: busy ? null : update,
      ),
      if ((downloading || paused) && fraction != null)
        LinearProgressIndicator(value: fraction),
    ],
  );
}
