import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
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
      best = (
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

Future<HttpClientResponse> _get(HttpClient client, Uri uri) async {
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
    final res = await req.close().timeout(const Duration(seconds: 25));
    if (res.statusCode == 200) return res;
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
  bool busy = false;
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
    if (busy) return;
    setState(() => busy = true);
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
      final apk = File('${dir.path}/update.apk');
      if (ready == null || !await apk.exists()) {
        ready = null;
        show('正在检查 GitHub 内测版本…');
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
        show('正在下载 v${release.version}…');
        await dir.create(recursive: true);
        final response = await _get(http, Uri.parse(release.url));
        var total = 0, percent = -1;
        final part = File('${dir.path}/update.part');
        try {
          await response
              .timeout(const Duration(seconds: 30))
              .map((chunk) {
                total += chunk.length;
                if (total > release.size) {
                  throw const FormatException('安装包大小异常');
                }
                final p = total * 100 ~/ release.size;
                if (percent != p) {
                  percent = p;
                  show('正在下载 v${release.version} · $p%');
                }
                return chunk;
              })
              .pipe(part.openWrite());
          show('正在验证安装包…');
          if (total != release.size ||
              (await sha256.bind(part.openRead()).first).toString() !=
                  release.hash) {
            throw const FormatException('安装包校验失败');
          }
          await part.rename(apk.path);
          ready = release;
        } finally {
          if (await part.exists()) await part.delete();
        }
      }
      if (!mounted) return;
      final ok = await _channel.invokeMethod<bool>('install', {
        'code': ready!.code,
        'version': ready!.version,
      });
      show(ok == true ? '已打开系统安装器，取消后可点此重试' : '请允许此来源安装应用，返回后点此继续');
    } on PlatformException catch (e) {
      ready = null;
      show(e.code == 'invalid' ? '包名、版本或签名不匹配，已停止安装' : '无法打开系统安装器，请检查安装权限');
    } on FormatException {
      ready = null;
      show('更新文件异常，已停止安装。点此重新检查');
    } catch (_) {
      show('更新失败，请检查网络、GitHub 访问或剩余空间后重试');
    } finally {
      client?.close(force: true);
      client = null;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SurfaceGroup(
    children: [
      ListTile(
        leading: const Mark(Icons.system_update_rounded, size: 36),
        title: Text(ready == null ? '检查并下载更新' : '安装 v${ready!.version}'),
        subtitle: Text(status),
        trailing: busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right_rounded),
        onTap: busy ? null : update,
      ),
    ],
  );
}
