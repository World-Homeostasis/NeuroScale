// 开屏验证控制访问。SQLCipher 使用设备记录内的随机密钥，便携备份另设口令。
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/helpers.dart' show constantTimeBytesEquality;
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import 'protected.dart';
import 'store.dart';
import 'definition.dart';

String _random() {
  final rng = Random.secure();
  return base64Encode(List.generate(32, (_) => rng.nextInt(256)));
}

Future<String> _derive(String pass, String salt) => Isolate.run(() async {
  final algorithm = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 600000,
    bits: 256,
  );
  final hash = await algorithm.deriveKey(
    secretKey: SecretKey(utf8.encode(pass)),
    nonce: base64Decode(salt),
  );
  return base64Encode(await hash.extractBytes());
});

class DeviceVault {
  static const channel = MethodChannel('neuroscale/key');
  Future<Uint8List> transform(String op, Uint8List data) async =>
      (await channel.invokeMethod<Uint8List>(op, data))!;
  Future<bool> authenticate() async {
    try {
      final auth = LocalAuthentication();
      return await auth.canCheckBiometrics &&
          (await auth.getAvailableBiometrics()).isNotEmpty &&
          await auth.authenticate(
            localizedReason: '验证身份以解锁 NeuroScale',
            biometricOnly: true,
          );
    } catch (_) {
      return false;
    }
  }
}

// The device key never leaves Android Keystore. The encrypted record lives
// outside SQLCipher, prefs and portable backups. No plaintext password is saved.
class AppLock {
  AppLock(this.dir, {DeviceVault? vault}) : vault = vault ?? DeviceVault();
  final Directory dir;
  final DeviceVault vault;
  File get file => File('${dir.path}/neuroscale.key');
  File get database => File('${dir.path}/neuroscale.secure');
  Json? _record;
  bool get enabled =>
      _record == null ? database.existsSync() : _record!['hash'] != null;
  bool get biometric => enabled && _record?['bio'] == true;
  bool get fresh => _record == null && !database.existsSync();
  Future<Json> _read(File source) async {
    final bytes = await vault.transform('open', await source.readAsBytes());
    final data = jsonDecode(utf8.decode(bytes)) as Json;
    if (data['v'] != 1 ||
        base64Decode(data['key']).length != 32 ||
        !data.containsKey('hash') ||
        data['bio'] is! bool) {
      throw StateError('设备密钥格式异常');
    }
    return data;
  }

  Future<void> load() async {
    if (file.existsSync()) _record = await _read(file);
  }

  // 先回读临时文件再替换。未确认能解封的记录不能成为唯一的开库凭据。
  Future<void> _write(Json data) async {
    final tmp = File('${file.path}.new');
    final sealed = await vault.transform(
      'seal',
      Uint8List.fromList(utf8.encode(jsonEncode(data))),
    );
    await tmp.writeAsBytes(sealed, flush: true);
    if (jsonEncode(await _read(tmp)) != jsonEncode(data)) {
      throw StateError('密钥校验失败');
    }
    await tmp.rename(file.path);
    _record = data;
  }

  Future<Json> _settings(String key, String? pass, bool bio) async {
    if (pass != null &&
        (pass.trim().isEmpty ||
            pass.runes.length < 4 ||
            pass.contains('\u0000'))) {
      throw StateError('密码至少 4 位');
    }
    final salt = _random();
    return {
      'v': 1,
      'key': key,
      'salt': salt,
      'hash': pass == null ? null : await _derive(pass, salt),
      'bio': pass != null && bio,
    };
  }

  Future<void> verify(String? pass, {bool useBio = false}) async {
    if (!enabled) return;
    if (useBio) {
      if (!biometric || !await vault.authenticate()) {
        throw StateError('未通过生物识别，可使用密码解锁');
      }
      return;
    }
    if (pass == null ||
        _record == null ||
        !constantTimeBytesEquality.equals(
          base64Decode(await _derive(pass, _record!['salt'])),
          base64Decode(_record!['hash']),
        )) {
      throw StateError('当前密码不正确');
    }
  }

  // 改密、关锁和切换生物识别均保留 key，只有旧库迁移需要 rekey。
  Future<void> configure(String current, String? next, bool bio) async {
    await verify(current);
    if (bio && !biometric && !await vault.authenticate()) {
      throw StateError('未通过生物识别，请检查系统录入或取消勾选');
    }
    await _write(await _settings(_record!['key'], next, bio));
  }

  Future<Store> open(
    Json? demo,
    String? pass, {
    bool useBio = false,
    bool enroll = false,
  }) async {
    await load();
    if (_record == null) {
      if (database.existsSync()) {
        if (pass == null || useBio) throw StateError('请先输入旧密码');
        // Check the old password before creating any device record.
        final old = await unlockDatabase(dir, pass, demo);
        await old.close();
      }
      if (enroll && (pass == null || !await vault.authenticate())) {
        throw StateError('未通过生物识别，请检查系统录入或取消勾选');
      }
      await _write({
        ...await _settings(_random(), pass, enroll),
        'migrating': database.existsSync(),
      });
    } else {
      await verify(pass, useBio: useBio);
    }
    final key = _record!['key'] as String;
    if (_record!['migrating'] == true) {
      if (!database.existsSync()) throw StateError('未找到待迁移的数据库');
      // A crash between saving the new key and rekeying can leave the old
      // password active. Probe before retrying, never replace a failed database.
      try {
        final probe = keyed(database, key);
        try {
          await probe.rows('SELECT 1');
        } finally {
          await probe.close();
        }
      } on StateError {
        if (pass == null || useBio) rethrow;
        final old = keyed(database, pass);
        try {
          await changePassword(old, dir, pass, key);
        } finally {
          await old.close();
        }
      }
      // 探测新密钥或用旧口令换密成功后才能清标志，中断重启仍可判断进度。
      await _write({..._record!, 'migrating': false});
    }
    return unlockDatabase(dir, key, demo);
  }
}
