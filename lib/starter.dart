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

Future<void> editPassword(BuildContext context) async {
  String old = '', next = '', again = '', msg = '';
  bool busy = false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, u) => PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('修改本机密码'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('仅修改本机主库密码。备份密码不变。4 位数字容易猜到，建议使用较长密码。'),
                for (final label in ['当前密码', '新密码（至少 4 位）', '重复新密码'])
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
                      if (next != again || next.runes.length < 4) {
                        u(() => msg = '新密码至少 4 位，两次须一致');
                        return;
                      }
                      u(() {
                        busy = true;
                        msg = '正在更新…';
                      });
                      try {
                        await changePassword(db, appDir!, old, next);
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
        .showSnackBar(const SnackBar(content: Text('本机密码已更新')));
  }
}
