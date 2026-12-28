// 以摘要区分下载缓存。分块写入后核验整个文件，补丁输出也须符合完整 APK 摘要。
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

typedef Payload = ({String url, int size, String hash});
typedef Reply = ({int status, String? range, Stream<List<int>> data});

class Paused implements Exception {
  const Paused();
}

Future<bool> matchesPayload(File file, Payload asset) async =>
    await file.exists() &&
    await file.length() == asset.size &&
    (await sha256.bind(file.openRead()).first).toString() == asset.hash;

// Each file belongs to one digest. Never append a 200 or an unrelated range.
Future<void> downloadPayload(
  File part,
  Payload asset, {
  required Future<Reply> Function(int) request,
  required bool Function() stopped,
  required void Function(int, int) progress,
  required void Function(int) retry,
  Duration delay = const Duration(seconds: 1),
}) async {
  const progressIntervalMs = 350;
  void check() {
    if (stopped()) throw const Paused();
  }

  for (int attempt = 0; ; attempt++) {
    check();
    try {
      int offset = await part.exists() ? await part.length() : 0;
      if (offset > asset.size) {
        await part.delete();
        offset = 0;
      }
      if (offset < asset.size) {
        final reply = await request(offset);
        check();
        if (reply.status == 200) {
          offset = 0;
        } else if (reply.status != 206 ||
            reply.range != 'bytes $offset-${asset.size - 1}/${asset.size}') {
          if (await part.exists()) await part.delete();
          throw const FormatException('续传范围异常');
        }
        final file = await part.open(
          mode: offset == 0 ? FileMode.write : FileMode.append,
        );
        // 每次请求重新计时，速度只统计本次新增字节，末块不受进度间隔限制。
        final timer = Stopwatch()..start();
        var receivedBytes = offset;
        int lastProgressMs = -500;
        try {
          await for (final block in reply.data.timeout(
            const Duration(seconds: 30),
          )) {
            check();
            if (receivedBytes + block.length > asset.size) {
              throw const FormatException('下载数据过长');
            }
            await file.writeFrom(block);
            receivedBytes += block.length;
            final elapsedMs = timer.elapsedMilliseconds;
            if (elapsedMs - lastProgressMs >= progressIntervalMs || receivedBytes == asset.size) {
              progress(receivedBytes, elapsedMs == 0 ? 0 : ((receivedBytes - offset) * 1000 ~/ elapsedMs));
              lastProgressMs = elapsedMs;
            }
          }
        } finally {
          await file.close();
        }
        check();
        if (receivedBytes != asset.size) throw const HttpException('下载中断');
      }
      if (!await matchesPayload(part, asset)) {
        await part.delete();
        throw const FormatException('文件摘要不符');
      }
      check();
      return;
    } catch (e) {
      check();
      if (attempt >= 3 ||
          (e is! TimeoutException &&
              e is! HttpException &&
              e is! SocketException &&
              e is! HandshakeException)) {
        rethrow;
      }
      retry(attempt + 1);
      await Future<void>.delayed(delay * (1 << attempt));
    }
  }
}

Future<void> prepareUpdate({
  required Directory dir,
  required Payload full,
  required Payload? patch,
  required Future<void> Function(File, Payload) fetch,
  required Future<void> Function() apply,
  required bool Function() stopped,
  required void Function() fallback,
}) async {
  final apk = File('${dir.path}/update.apk');
  final output = File('${dir.path}/merged.tmp');
  final part = File('${dir.path}/${full.hash}.part');
  final delta = File('${dir.path}/${patch?.hash}.part');
  await dir.create(recursive: true);
  await for (final f in dir.list(followLinks: false)) {
    if (f is File &&
        f.path.endsWith('.part') &&
        f.path != part.path &&
        f.path != delta.path) {
      await f.delete();
    }
  }
  final stale = File('${dir.path}/patch.nsd');
  if (await stale.exists()) await stale.delete();
  if (await output.exists()) await output.delete();
  if (await apk.exists()) {
    if (await matchesPayload(apk, full)) return;
    await apk.delete();
  }
  // 已有完整包下载进度时优先续传。暂停或网络中断不应直接触发整包下载。
  if (patch != null && !await part.exists()) {
    try {
      await fetch(delta, patch);
      if (stopped()) throw const Paused();
      final input = await delta.rename('${dir.path}/patch.nsd');
      try {
        await apply();
        if (!await matchesPayload(output, full)) {
          throw const FormatException('合成校验失败');
        }
        await output.rename(apk.path);
        return;
      } finally {
        if (await input.exists()) await input.delete();
        if (await output.exists()) await output.delete();
      }
    } on Paused {
      rethrow;
    } on SocketException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } on HandshakeException {
      rethrow;
    } on HttpException catch (e) {
      if (e.message != 'HTTP 404' && e.message != 'HTTP 410') rethrow;
      fallback();
    } catch (_) {
      if (stopped()) throw const Paused();
      fallback();
    }
  }
  if (stopped()) throw const Paused();
  await fetch(part, full);
  await part.rename(apk.path);
}
