// 解锁及整库恢复后补齐缺少的内置版本，也提供开屏认证设置。
part of 'main.dart';

Future<void> seedScales(Store target) async {
  final templates = (jsonDecode(
    await rootBundle.loadString('assets/starter.json'),
  ) as List).cast<Json>();
  templates.addAll(
    (jsonDecode(await rootBundle.loadString('assets/common.json')) as List)
        .cast<Json>(),
  );
  await target.transaction(() async {
    // 只按版本键补缺，不用随包内容覆盖已保存的定义或用户选定的活动版。
    for (final item in templates) {
      if ((await target.rows('SELECT 1 FROM versions WHERE version_id=?', [
        versionId(item),
      ])).isEmpty) {
        await target.publish(item);
      }
    }
    if ((await target.rows("SELECT 1 FROM prefs WHERE k='pack.ns_mg'"))
        .isEmpty) {
      await target.pref(
        'pack.ns_mg',
        jsonEncode({
          'key': 'pack.ns_mg',
          'name': '重症肌无力 · MG-ADL + QMG',
          'ids': ['ns_mgadl', 'ns_qmg'],
        }),
      );
    }
  });
}

// 这里编辑本机认证设置，备份密码只在创建或恢复备份时使用。
Future<void> editPassword(
  BuildContext context, {
  bool disable = false,
  bool? biometric,
}) async {
  final access = deviceLock!;
  final existing = access.enabled;
  final changing = !disable && biometric == null;
  bool bio = biometric ?? access.biometric;
  final title = disable
      ? '关闭开屏锁'
      : biometric != null
      ? (bio ? '启用生物识别' : '关闭生物识别')
      : existing
      ? '修改密码'
      : '开启开屏锁';
  String old = '', next = '', again = '', msg = '';
  bool busy = false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, u) => PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('本机数据始终加密，备份密码保持不变。'),
                for (final label in [
                  if (existing) '当前密码',
                  if (changing) ...['新密码（至少 4 位）', '重复新密码'],
                ])
                  TextField(
                    obscureText: true,
                    enabled: !busy,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: label),
                    onChanged: (v) {
                      if (label == '当前密码') {
                        old = v;
                      } else if (label == '重复新密码') {
                        again = v;
                      } else {
                        next = v;
                      }
                    },
                  ),
                if (!existing)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用指纹 / 生物识别'),
                    value: bio,
                    onChanged: busy ? null : (v) => u(() => bio = v == true),
                  ),
                Text(msg),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (changing &&
                          (next != again || next.runes.length < 4)) {
                        u(() => msg = '新密码至少 4 位，两次须一致');
                        return;
                      }
                      u(() {
                        busy = true;
                        msg = '正在更新…';
                      });
                      try {
                        await access.configure(
                          old,
                          disable
                              ? null
                              : changing
                              ? next
                              : old,
                          bio && !disable,
                        );
                        if (c.mounted) Navigator.pop(c, true);
                      } catch (e) {
                        if (c.mounted) {
                          u(() {
                            busy = false;
                            msg = e is StateError
                                ? e.message
                                : '修改失败，请检查当前密码和存储空间';
                          });
                        }
                      }
                    },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok == true && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('安全设置已更新')));
  }
}
