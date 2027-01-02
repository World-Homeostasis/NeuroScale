// 订阅目录与单表安装协议。appVersion 的声明格式由发布脚本精确匹配。
import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'definition.dart';
import 'store.dart';

const official =
    'https://world-homeostasis.github.io/NeuroScale-Library/index.json';
const appVersion = '1.3.0';
const maxIndex = 4194304;
Uri safeUrl(String raw) {
  final u = Uri.parse(raw);
  check(
    u.scheme == 'https' &&
        u.host.isNotEmpty &&
        u.userInfo.isEmpty &&
        !u.hasFragment,
    '请使用 HTTPS 地址',
  );
  return u;
}

bool compatible(Json item) {
  if (![1, 2].contains(item['schema_version'])) return false;
  final min = item['min_app'];
  if (min is! String || !RegExp(r'^\d{1,8}\.\d{1,8}\.\d{1,8}$').hasMatch(min)) {
    return false;
  }
  final a = appVersion.split('.'), b = min.split('.');
  for (int i = 0; i < 3; i++) {
    final diff = int.parse(a[i]) - int.parse(b[i]);
    if (diff != 0) return diff > 0;
  }
  return true;
}

String localId(String source, Json d) =>
    'net_${sha256.convert(utf8.encode(jsonEncode([source, d['scale_id']]))).toString().substring(0, 48)}';
Future<List<int>> download(String url, int limit) async {
  final uri = safeUrl(url);
  for (int i = 0; i < 3; i++) {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    Future<List<int>> request() async {
      final req = await c.getUrl(uri);
      req.followRedirects = false;
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      check(res.contentLength <= limit, '文件过大');
      final data = <int>[];
      await for (final chunk in res) {
        check(data.length + chunk.length <= limit, '文件过大');
        data.addAll(chunk);
      }
      if (res.compressionState !=
              HttpClientResponseCompressionState.decompressed &&
          res.contentLength >= 0 &&
          data.length != res.contentLength) {
        throw const HttpException('下载中断');
      }
      return data;
    }

    try {
      return await request().timeout(const Duration(seconds: 22));
    } on FormatException {
      rethrow;
    } catch (_) {
      if (i == 2) rethrow;
    } finally {
      c.close(force: true);
    }
    await Future<void>.delayed(Duration(milliseconds: 500 * (i + 1)));
  }
  throw StateError('下载失败');
}

Json parseIndex(List<int> bytes) {
  check(bytes.length <= maxIndex, '目录过大');
  final Json r = jsonDecode(utf8.decode(bytes));
  final id = RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$');
  check(
    r['registry_version'] == 1 &&
        id.hasMatch(r['source_id']) &&
        r['name'] is String &&
        r['scales'] is List &&
        r['scales'].length <= 5000,
    '无效订阅目录',
  );
  final keys = <String>{};
  for (final Json d in r['scales']) {
    check(
      id.hasMatch(d['scale_id']) &&
          d['version'] is int &&
          d['version'] > 0 &&
          keys.add(versionId(d)) &&
          d['size'] is int &&
          d['size'] > 0 &&
          d['size'] <= maxBytes &&
          d['name'] is String &&
          d['min_app'] is String &&
          (d['disease_category'] == null || d['disease_category'] is String) &&
          RegExp(r'^[0-9a-f]{64}$').hasMatch(d['sha256']) &&
          d['withdrawn'] is bool &&
          d['scoring_changed'] is bool &&
          (d['tags'] == null ||
              d['tags'] is List && d['tags'].every((x) => x is String)),
      '无效或重复条目',
    );
    safeUrl(d['url']);
  }
  return r;
}

class Registry {
  Registry(this.db, {this.fetch = download});
  final Store db;
  final Future<List<int>> Function(String, int) fetch;
  final prefs = <String, String>{};
  List<Json> sources = [];
  // 仅装载本地来源和偏好。新增、预览与手动同步各自显式请求网络。
  Future<void> load() async {
    prefs.clear();
    for (final a in await db.rows(
      "SELECT * FROM prefs WHERE k LIKE 'net.%' OR k LIKE 'off.%'",
    )) {
      prefs[a['k']] = a['v'];
    }
    sources = prefs.containsKey('net.sources')
        ? (jsonDecode(prefs['net.sources']!) as List).cast<Json>()
        : [
            {'url': official, 'enabled': true},
          ];
    await _backfill();
  }

  Future<void> put(String k, String v) async {
    await db.pref(k, v);
    prefs[k] = v;
  }

  Future<void> save() => put('net.sources', jsonEncode(sources));
  Json? cache(Json s) => s['index'];
  Future<bool> refresh(Json s) async {
    var success = false;
    try {
      List<int> raw;
      try {
        raw = await fetch(s['url'], maxIndex);
      } on IOException {
        if (s['fallback'] == null || cache(s) == null) {
          rethrow;
        }
        raw = await fetch(s['fallback'], maxIndex);
      }
      final r = parseIndex(raw);
      final old = cache(s);
      check(old == null || old['source_id'] == r['source_id'], '来源 ID 已改变');
      if (old != null) {
        final hashes = {
          for (final Json d in old['scales']) versionId(d): d['sha256'],
        };
        for (final Json d in r['scales']) {
          check(
            !hashes.containsKey(versionId(d)) ||
                hashes[versionId(d)] == d['sha256'],
            '历史版本被改写',
          );
        }
      }
      s['index'] = r;
      s['time'] = now();
      s['status'] = '连接正常';
      success = true;
    } catch (e) {
      s['status'] = '连接失败 · 保留缓存 · ${e.runtimeType}';
    }
    await save();
    if (success) await _backfill();
    return success;
  }

  Future<void> refreshAll() async {
    final active = sources.where((s) => s['enabled'] == true).toList();
    var allOk = active.isNotEmpty;
    for (final s in active) {
      if (!await refresh(s)) allOk = false;
    }
    // 没有启用源或只成功了一部分时，不能把这次操作记为全量成功。
    if (allOk) {
      await put('net.last', now());
    }
  }

  String key(Json s, Json d) =>
      localId(jsonEncode([s['url'], cache(s)?['source_id']]), d);
  // Preserve the historical local key. Only an installed, hash-matched version
  // can inherit a source mapping. Local edits and copies remain independent.
  String _origin(Json s, Json d) => jsonEncode({
    'source_id': cache(s)!['source_id'],
    'url': s['url'],
    'scale_id': d['scale_id'],
    'version': d['version'],
    'local_id': key(s, d),
    'sha256': d['sha256'],
  });

  Json portable(Json local) {
    final id = versionId(local);
    final raw = prefs['net.origin.$id'];
    if (raw == null) return local;
    final Json origin = jsonDecode(raw);
    if (origin['local_id'] != local['scale_id'] ||
        origin['version'] != local['version'] ||
        origin['sha256'] != prefs['net.hash.$id'] ||
        localId(jsonEncode([origin['url'], origin['source_id']]), origin) !=
            local['scale_id']) {
      return local;
    }
    return {...local, 'scale_id': origin['scale_id']};
  }

  Future<void> _backfill() async {
    final missing = prefs.keys
        .where(
          (k) =>
              k.startsWith('net.hash.') &&
              !prefs.containsKey('net.origin.${k.substring(9)}'),
        )
        .toSet();
    if (missing.isEmpty) return;
    for (final source in sources) {
      for (final Json d in cache(source)?['scales'] ?? []) {
        final local = '${key(source, d)}@${d["version"]}';
        if (missing.contains('net.hash.$local') &&
            prefs['net.hash.$local'] == d['sha256']) {
          await put('net.origin.$local', _origin(source, d));
        }
      }
    }
  }

  Future<Json> preview(Json s, Json d) async {
    check(compatible(d) && d['withdrawn'] == false, '版本不兼容或已下架');
    final bytes = await fetch(d['url'], maxBytes);
    check(
      bytes.length == d['size'] &&
          sha256.convert(bytes).toString() == d['sha256'],
      '文件损坏',
    );
    final x = parseDefinition(utf8.decode(bytes));
    check(
      x['schema_version'] == d['schema_version'] &&
          versionId(x) == versionId(d) &&
          titleOf(x) == d['name'],
      '目录信息不匹配',
    );
    // 核对原始版本和摘要后才改为来源隔离的本地 ID。旧版规则按定义内容识别。
    x['scale_id'] = key(s, d);
    return x;
  }

  Future<void> install(Json s, Json d) async {
    final x = await preview(s, d);
    final id = key(s, d);
    // 定义、活动版与安装凭据一起落库。提交成功后才更新内存状态。
    final origin = _origin(s, d);
    final v = versionId(x);
    await db.transaction(() async {
      final saved = await db.rows('SELECT v FROM prefs WHERE k=?', [
        'net.hash.$v',
      ]);
      check(saved.isEmpty || saved.single['v'] == d['sha256'], '历史版本被改写');
      await db.publish(x);
      await db.pref('net.origin.$v', origin);
      await db.activate(id, versionId(x));
      await db.pref('off.$id', '0');
      await db.pref('net.inst.$id', '${d['version']}');
      await db.pref('net.hash.${versionId(x)}', d['sha256']);
    });
    prefs['net.origin.$v'] = origin;
    prefs['net.hash.$v'] = d['sha256'];
    prefs['net.inst.$id'] = '${d['version']}';
    prefs['off.$id'] = '0';
  }
}
