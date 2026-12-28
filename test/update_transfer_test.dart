import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/update_transfer.dart';

void main() {
  late Directory dir;
  late File part;
  setUp(() {
    dir = Directory.systemTemp.createTempSync();
    part = File('${dir.path}/file.part');
  });
  tearDown(() => dir.deleteSync(recursive: true));
  const bytes = [1, 2, 3, 4];
  final full = (url: 'apk', size: 4, hash: sha256.convert(bytes).toString());
  final patch = (url: 'delta', size: 1, hash: sha256.convert([9]).toString());
  Reply reply(int status, List<int> data, [String? range]) =>
      (status: status, data: Stream.value(data), range: range);
  bool paused = false;
  Future<void> get(Future<Reply> Function(int) request, {bool pause = false}) =>
      downloadPayload(
        part,
        full,
        request: request,
        stopped: () => paused,
        progress: (_, _) => paused = pause,
        retry: (_) {},
        delay: Duration.zero,
      );
  test('暂停、保留前缀、下次从偏移继续', () async {
    await expectLater(
      get((_) async => reply(200, [1, 2]), pause: true),
      throwsA(isA<Paused>()),
    );
    expect(await part.readAsBytes(), [1, 2]);
    paused = false;
    await get((n) async {
      expect(n, 2);
      return reply(206, [3, 4], 'bytes 2-3/4');
    });
    expect(await part.readAsBytes(), bytes);
  });
  test('中断自动重试，服务器忽略 Range 时从头覆盖', () async {
    final offsets = <int>[];
    await get((n) async {
      offsets.add(n);
      return reply(200, n == 0 ? [1, 2] : bytes);
    });
    expect(offsets, [0, 2]);
    expect(await part.readAsBytes(), bytes);
  });
  test('最多三次重试，拒绝错误范围和摘要', () async {
    var attempts = 0;
    await expectLater(
      get((_) async {
        attempts++;
        throw const SocketException('offline');
      }),
      throwsA(isA<SocketException>()),
    );
    expect(attempts, 4);
    await part.writeAsBytes([1]);
    await expectLater(
      get((_) async => reply(206, [2, 3, 4], 'bytes 0-2/4')),
      throwsFormatException,
    );
    await expectLater(
      get((_) async => reply(200, [4, 3, 2, 1])),
      throwsFormatException,
    );
    expect(await part.exists(), false);
  });
  for (final valid in [true, false]) {
    test('增量合成校验及完整包回退 valid=$valid', () async {
      final requests = <String>[];
      await prepareUpdate(
        dir: dir,
        full: full,
        patch: patch,
        stopped: () => false,
        fetch: (file, a) async {
          requests.add(a.url);
          await file.writeAsBytes(a == patch ? [9] : bytes);
        },
        apply: () async {
          await File('${dir.path}/merged.tmp')
              .writeAsBytes(valid ? bytes : [1, 2, 3, 0]);
        },
        fallback: () => expect(valid, isFalse),
      );
      expect(requests, valid ? ['delta'] : ['delta', 'apk']);
      expect(await File('${dir.path}/update.apk').readAsBytes(), bytes);
      expect(dir.listSync(), hasLength(1));
    });
  }
}
