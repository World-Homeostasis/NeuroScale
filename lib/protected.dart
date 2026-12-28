// 负责 SQLCipher 开库、历史明文库及其副本的迁移。开库失败须保留原数据。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show Uint8List, listEquals;

import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:drift/native.dart';

import 'store.dart';
import 'session.dart';

Store keyed(File file, String pass) {
  if (pass.runes.length < 4 || pass.contains('\u0000')) {
    throw StateError('密码至少 4 位');
  }
  final handle = sqlite3.open(file.path);
  try {
    if (handle.select('PRAGMA cipher_version').isEmpty) {
      throw StateError('缺少 SQLCipher');
    }
    final quoted = pass.replaceAll("'", "''");
    handle.execute("PRAGMA key='$quoted'");
    handle.select('SELECT count(*) FROM sqlite_master');
    handle.execute('PRAGMA temp_store=MEMORY');
    return Store(NativeDatabase.opened(handle));
  } catch (_) {
    handle.close();
    throw StateError('密码错误或数据库不可用');
  }
}

Future<Store> unlockDatabase(Directory dir, String pass, Json demo) async {
  final secure = File('${dir.path}/neuroscale.secure');
  final plain = File('${dir.path}/neuroscale.db');
  final staging = File('${secure.path}.staging');
  if (!secure.existsSync()) {
    Json? original;
    if (plain.existsSync()) {
      final old = Store(NativeDatabase(plain));
      try {
        original = await old.snapshot();
      } finally {
        await old.close();
      }
    }
    if (staging.existsSync()) staging.deleteSync();
    final tmp = keyed(staging, pass);
    try {
      if (original != null && (original['versions'] as List).isNotEmpty) {
        await tmp.restore(original);
      }
      await tmp.publish(demo);
      if (original != null &&
          (original['versions'] as List).isEmpty &&
          (original['patients'] as List).isNotEmpty) {
        throw StateError('原库缺少定义');
      }
    } finally {
      await tmp.close();
    }
    final checkDb = keyed(staging, pass);
    try {
      final restored = await checkDb.snapshot();
      if (original != null) {
        for (final t in Store.tables) {
          final rows = restored[t] as List;
          final prior = original[t] as List;
          if (rows.length < prior.length ||
              jsonEncode(rows.take(prior.length).toList()) !=
                  jsonEncode(prior)) {
            throw StateError('迁移校验失败');
          }
        }
      }
      if ((await checkDb.rows('pragma integrity_check')).single.values.first !=
          'ok') {
        throw StateError('数据库校验失败');
      }
    } finally {
      await checkDb.close();
    }
    // 重开临时密文库并核对原表前缀和完整性后，才能接管正式路径。
    staging.renameSync(secure.path);
  }
  final validation = keyed(secure, pass);
  try {
    await validation.rows("SELECT 1");
  } finally {
    await validation.close();
  }
  await protectLegacyCopies(dir, pass);
  Json? prior;
  if (plain.existsSync()) {
    final old = Store(NativeDatabase(plain));
    try {
      prior = await old.snapshot();
    } finally {
      await old.close();
    }
  }
  final opened = keyed(secure, pass);
  try {
    await opened.publish(demo);
    if (prior != null) {
      final next = await opened.snapshot();
      for (final t in Store.tables) {
        if (canonical(prior[t]) !=
            canonical((next[t] as List).take(prior[t].length).toList())) {
          throw StateError('保留未确认旧库');
        }
      }
      plain.deleteSync();
    }
    return opened;
  } catch (_) {
    await opened.close();
    rethrow;
  }
}

// Older v1 upgrades left a private copy. Wrap it byte-for-byte, independently
// of the current database; never treat this archive as an importable .nsb.
Future<void> protectLegacyCopies(Directory dir, String pass) async {
  for (final f in dir.listSync(followLinks: false).whereType<File>()) {
    if (!RegExp(r'^neuroscale\.db\.v1-[a-fA-F0-9-]{36}\.backup$')
        .hasMatch(f.uri.pathSegments.last)) {
      continue;
    }
    final dest = File('${f.path}.secure'), tmp = File('${dest.path}.tmp');
    if (!dest.existsSync()) {
      if (tmp.existsSync()) tmp.deleteSync();
      final storage = keyed(tmp, pass);
      try {
        await storage.transaction(() async {
          await storage.customStatement(
            'CREATE TABLE original_chunks(part INTEGER PRIMARY KEY,content BLOB NOT NULL)',
          );
          int n = 0;
          await for (final data in f.openRead()) {
            await storage.customStatement(
              'INSERT INTO original_chunks VALUES(?,?)',
              [n++, Uint8List.fromList(data)],
            );
          }
        });
      } finally {
        await storage.close();
      }
    }
    final source = dest.existsSync() ? dest : tmp;
    final verify = keyed(source, pass);
    final input = f.openSync();
    try {
      final count =
          (await verify.rows('SELECT COUNT(*) AS n FROM original_chunks'))
                  .single['n']
              as int;
      for (int i = 0; i < count; i++) {
        final chunk =
            (await verify.rows(
                  'SELECT content FROM original_chunks WHERE part=?',
                  ['$i'],
                )).single['content']
                as Uint8List;
        if (!listEquals(input.readSync(chunk.length), chunk)) {
          throw StateError('旧副本校验失败');
        }
      }
      if (input.positionSync() != input.lengthSync()) {
        throw StateError('旧副本长度异常');
      }
    } finally {
      input.closeSync();
      await verify.close();
    }
    if (source == tmp) tmp.renameSync(dest.path);
    f.deleteSync();
  }
}

// 这里改变数据库本身的凭据。日常修改开屏密码走 AppLock.configure。
Future<void> changePassword(
  Store store,
  Directory dir,
  String current,
  String next,
) async {
  if (next.runes.length < 4 || next.contains('\u0000') || next.trim().isEmpty) {
    throw StateError('新密码至少 4 位');
  }
  final file = File('${dir.path}/neuroscale.secure');
  void verify(String pass) {
    final handle = sqlite3.open(file.path);
    try {
      if (handle.select('PRAGMA cipher_version').isEmpty) {
        throw StateError('未加载加密库');
      }
      final quoted = pass.replaceAll("'", "''");
      handle.execute("PRAGMA key='$quoted'");
      handle.select('SELECT count(*) FROM sqlite_master');
    } finally {
      handle.close();
    }
  }

  try {
    verify(current);
  } catch (_) {
    throw StateError('当前密码不正确');
  }
  final escaped = next.replaceAll("'", "''");
  await store.customStatement("PRAGMA rekey='$escaped'");
  verify(next);
}
