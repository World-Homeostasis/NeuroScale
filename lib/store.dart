// 七表、迁移和事务的边界。活动定义用于新评估，历史记录保留当时的定义与结果。
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:uuid/uuid.dart';

import 'session.dart';

String uid() => const Uuid().v4();
String now() => DateTime.now().toIso8601String();

Store openStore(File file) {
  if (file.existsSync() && file.lengthSync() > 0) {
    final old = sqlite3.open(file.path);
    try {
      if (old.select('PRAGMA user_version').single.values.first == 1) {
        final backup = '${file.path}.v1-${uid()}.backup';
        old.execute('VACUUM INTO ?', [backup]);
        final copy = sqlite3.open(backup);
        try {
          if (copy.select('pragma integrity_check').single.values.first !=
              'ok') {
            throw StateError('快照校验失败');
          }
        } finally {
          copy.close();
        }
      }
    } finally {
      old.close();
    }
  }
  return Store(NativeDatabase(file));
}

class Store extends GeneratedDatabase {
  Store(super.executor);
  @override
  int get schemaVersion => 4;
  Future<void> createDeviceTable() => customStatement(
    'CREATE TABLE drug_device(k TEXT PRIMARY KEY,v TEXT NOT NULL)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  Future<void> _schema() async {
    for (final sql in [
      'CREATE TABLE scales(scale_id TEXT PRIMARY KEY NOT NULL)',
      'CREATE TABLE versions(version_id TEXT PRIMARY KEY NOT NULL,scale_id TEXT NOT NULL REFERENCES scales(scale_id),version INTEGER NOT NULL,definition TEXT NOT NULL, UNIQUE(scale_id,version), UNIQUE(scale_id,version_id,version))',
      'CREATE TABLE assessments(id TEXT PRIMARY KEY,visit TEXT NOT NULL REFERENCES encounters(id),scale_id TEXT NOT NULL,version_id TEXT NOT NULL,version INTEGER NOT NULL,started TEXT NOT NULL,submitted TEXT,body TEXT NOT NULL,FOREIGN KEY(scale_id,version_id,version) REFERENCES versions(scale_id,version_id,version))',
      'CREATE INDEX by_visit ON assessments(visit)',
      'CREATE INDEX by_version ON assessments(version_id)',
      "CREATE TRIGGER freeze BEFORE UPDATE ON assessments WHEN OLD.submitted IS NOT NULL BEGIN SELECT RAISE(ABORT,'immutable'); END",
      "CREATE TRIGGER frozen_definition BEFORE UPDATE ON versions BEGIN SELECT RAISE(ABORT,'immutable'); END",
      "CREATE TRIGGER keep_definition BEFORE DELETE ON versions BEGIN SELECT RAISE(ABORT,'immutable'); END",
    ]) {
      await customStatement(sql);
    }
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys=ON');
    },
    onCreate: (_) => transaction(() async {
      for (final sql in [
        'CREATE TABLE patients(id TEXT PRIMARY KEY,pid TEXT NOT NULL UNIQUE COLLATE NOCASE,name TEXT NOT NULL)',
        'CREATE TABLE encounters(id TEXT PRIMARY KEY,patient TEXT NOT NULL REFERENCES patients(id),kind TEXT NOT NULL,started TEXT NOT NULL)',
        'CREATE INDEX by_patient ON encounters(patient)',
        'CREATE TABLE prefs(k TEXT PRIMARY KEY,v TEXT NOT NULL)',
      ]) {
        await customStatement(sql);
      }
      await createDeviceTable();
      await _schema();
      await upgrade3();
    }),
    onUpgrade: (_, from, to) => transaction(() async {
      await createDeviceTable();
      if (from == 3) return;
      if (from == 2) {
        await upgrade3();
        return;
      }
      if (from != 1 || to != 4) throw StateError('未支持的迁移');
      for (final sql in [
        'DROP TRIGGER IF EXISTS freeze',
        'DROP INDEX IF EXISTS by_visit',
        'ALTER TABLE assessments RENAME TO old_a',
        'ALTER TABLE versions RENAME TO old_v',
      ]) {
        await customStatement(sql);
      }
      await _schema();
      for (final r in await rows('SELECT * FROM old_v ORDER BY version')) {
        final Json d = jsonDecode(r['definition']);
        validate(d);
        if (d['version'] != r['version']) {
          throw StateError('旧量表不匹配');
        }
        await _insert(d, r['definition']);
      }
      await customStatement(
        "INSERT INTO assessments SELECT a.id,a.visit,v.scale_id,v.version_id,a.version,a.started,a.submitted,a.body FROM old_a a LEFT JOIN versions v ON v.version=a.version ORDER BY a.rowid",
      );
      for (final r in await rows(
        'SELECT a.body,v.definition FROM assessments a LEFT JOIN versions v USING(version_id)',
      )) {
        if (r['definition'] == null ||
            canonical(jsonDecode(r['body'])['scale']) !=
                canonical(jsonDecode(r['definition']))) {
          throw StateError('历史快照不匹配');
        }
      }
      await customStatement('DROP TABLE old_a');
      await customStatement('DROP TABLE old_v');
      await upgrade3();
      if ((await rows('PRAGMA foreign_key_check')).isNotEmpty) {
        throw StateError('关联校验失败');
      }
    }),
  );
  Future<List<Json>> rows(String sql, [List<String> args = const []]) async =>
      (await customSelect(
        sql,
        variables: args.map(Variable.withString).toList(),
      ).get()).map((r) => r.data).toList();
  Future<void> patient(String pid, String name, [Json? info]) async {
    if (pid.trim().isEmpty) throw ArgumentError('PID');
    await customStatement(
      'INSERT INTO patients(id,pid,name,info,created) VALUES(?,?,?,?,?)',
      [uid(), pid.trim(), name.trim(), jsonEncode(info ?? {}), now()],
    );
  }

  Future<void> pref(String key, String value) =>
      customStatement('INSERT OR REPLACE INTO prefs VALUES(?,?)', [key, value]);
  Future<void> _insert(Json d, String text) async {
    await customStatement('INSERT OR IGNORE INTO scales VALUES(?)', [
      d['scale_id'],
    ]);
    await customStatement('INSERT INTO versions VALUES(?,?,?,?)', [
      versionId(d),
      d['scale_id'],
      d['version'],
      text,
    ]);
  }

  // 同键规范化后等价才可复用。冲突不能用覆盖定义的方式解决。
  Future<bool> publish(Json input) {
    final Json d = jsonDecode(jsonEncode(input));
    validate(d);
    return transaction(() async {
      final old = await rows(
        'SELECT definition FROM versions WHERE version_id=?',
        [versionId(d)],
      );
      if (old.isNotEmpty) {
        if (canonical(jsonDecode(old.single['definition'])) != canonical(d)) {
          throw StateError('同编号同版本内容冲突，请升级版本或复制新量表');
        }
        return false;
      }
      await _insert(d, jsonEncode(d));
      return true;
    });
  }

  Future<int> installCollection(Iterable<Json> selected) =>
      transaction(() async {
        var added = 0;
        for (final d in selected) {
          if (await publish(d)) added++;
        }
        return added;
      });

  Future<List<Json>> catalog() async => [
    for (final r in await rows('SELECT scale_id FROM scales ORDER BY rowid'))
      await active(r['scale_id']),
  ];
  Future<Json> active(String id) async => jsonDecode(
    (await rows(
      "SELECT definition FROM versions WHERE scale_id=? ORDER BY (version_id=(SELECT v FROM prefs WHERE k='active.'||scale_id)) DESC,version DESC LIMIT 1",
      [id],
    )).single['definition'],
  );
  Future<void> activate(String id, String? version) async {
    if (version == null) {
      await customStatement('DELETE FROM prefs WHERE k=?', ['active.$id']);
      return;
    }
    check(
      (await rows(
        'SELECT version_id FROM versions WHERE scale_id=? AND version_id=?',
        [id, version],
      )).isNotEmpty,
      '版本不存在',
    );
    await pref('active.$id', version);
  }

  Future<List<Json>> records([String? patient]) => rows(
    'SELECT a.*,e.kind,e.patient,e.encounter_date,p.pid,p.name,p.info,x.reason,x.replacement,x.changed,coalesce(x.state,iif(a.submitted IS NULL,\'draft\',\'valid\')) AS status FROM assessments a JOIN encounters e ON a.visit=e.id JOIN patients p ON e.patient=p.id LEFT JOIN changes x ON x.original=a.id ${patient == null ? "" : "WHERE p.id=?"} ORDER BY a.assessed_at DESC,a.rowid DESC',
    [?patient],
  );
  Future<String> start(
    String patient,
    String kind, {
    String? visit,
    required String scaleId,
    int? expected,
    String? assessed,
    String? encounterDate,
    String node = '',
    Json? manual,
  }) => transaction(() async {
    final v = visit ?? uid(), id = uid(), stamp = now();
    check(
      (await rows('SELECT id FROM patients WHERE id=? AND archived=0', [
        patient,
      ])).isNotEmpty,
      '请先恢复患者',
    );
    if (visit == null) {
      await customStatement('INSERT INTO encounters VALUES(?,?,?,?,?)', [
        v,
        patient,
        kind,
        stamp,
        encounterDate ?? (assessed ?? stamp).substring(0, 10),
      ]);
    } else if ((await rows(
      'SELECT id FROM encounters WHERE id=? AND patient=?',
      [v, patient],
    )).isEmpty) {
      throw StateError('就诊归属不匹配');
    }
    final scale = await active(scaleId);
    if (expected != null && expected != scale['version']) {
      throw StateError('量表版本已改变，请重新核对');
    }
    await customStatement(
      'INSERT INTO assessments VALUES(?,?,?,?,?,?,?,?,?,?,NULL,NULL)',
      [
        id,
        v,
        scaleId,
        versionId(scale),
        scale['version'],
        stamp,
        manual == null ? null : stamp,
        manual == null
            ? (Session.start(
                scale,
                whole: (await rows(
                  "SELECT 1 FROM prefs WHERE k='view.single' AND v='1'",
                )).isEmpty,
              )..data['node'] = node).encode()
            : manualBody(scale, {...manual, 'node': node}),
        assessed ?? stamp,
        stamp,
      ],
    );
    return id;
  });
  // 只写未提交行，并核对定义序列化原文。提交和替代关系须同事务生效。
  Future<void> save(String id, Session s, {bool submit = false}) =>
      transaction(() async {
        final json = s.encode(submit: submit);
        final count = await customUpdate(
          'UPDATE assessments SET body=?,submitted=?,updated_at=? WHERE id=? AND submitted IS NULL AND version_id=? AND version_id IN (SELECT version_id FROM versions WHERE definition=?)',
          variables: [
            Variable.withString(json),
            Variable<String>(submit ? now() : null),
            Variable.withString(now()),
            Variable.withString(id),
            Variable.withString(versionId(s.scale)),
            Variable.withString(jsonEncode(s.scale)),
          ],
        );
        if (count != 1) throw StateError('记录不存在、已提交或定义不一致');

        if (submit) await replaceParent(id);
      });
  Future<void> upgrade3() async {
    for (final q in [
      "ALTER TABLE patients ADD info TEXT NOT NULL DEFAULT '{}'",
      'ALTER TABLE patients ADD created TEXT',
      'ALTER TABLE patients ADD archived INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE encounters ADD encounter_date TEXT',
      'UPDATE encounters SET encounter_date=substr(started,1,10)',
      'ALTER TABLE assessments ADD assessed_at TEXT',
      'ALTER TABLE assessments ADD updated_at TEXT',
      'ALTER TABLE assessments ADD parent TEXT REFERENCES assessments(id)',
      'ALTER TABLE assessments ADD explanation TEXT',
      // 迁移需回填旧记录的时间列，完成后在同一事务恢复冻结保护。
      'DROP TRIGGER freeze',
      'UPDATE assessments SET assessed_at=started,updated_at=coalesce(submitted,started)',
      "CREATE TRIGGER freeze BEFORE UPDATE ON assessments WHEN OLD.submitted IS NOT NULL BEGIN SELECT RAISE(ABORT,'immutable'); END",
      'CREATE UNIQUE INDEX one_revision ON assessments(parent)',
      'CREATE TABLE changes(original TEXT PRIMARY KEY REFERENCES assessments(id),state TEXT NOT NULL,reason TEXT NOT NULL,replacement TEXT REFERENCES assessments(id),changed TEXT NOT NULL)',
    ]) {
      await customStatement(q);
    }
  }

  Future<void> replaceParent(String id) async {
    final r = (await rows(
      'SELECT parent,explanation FROM assessments WHERE id=?',
      [id],
    )).single;
    if (r['parent'] != null) {
      await customStatement('INSERT INTO changes VALUES(?,?,?,?,?)', [
        r['parent'],
        'replaced',
        r['explanation'],
        id,
        now(),
      ]);
    }
  }

  // 作废只留变更记录。普通修订待提交时替代原记录，补录修订在这里直接完成。
  Future<String?> correct(
    String id,
    String why, {
    bool voidIt = false,
    Json? manual,
  }) => transaction(() async {
    check(why.trim().isNotEmpty, '必须填写原因');
    final a = await rows(
      'SELECT * FROM assessments WHERE id=? AND submitted IS NOT NULL AND id NOT IN (SELECT original FROM changes) AND NOT EXISTS(SELECT 1 FROM assessments WHERE parent=?)',
      [id, id],
    );
    check(a.isNotEmpty, '记录已变更或有待完成修订');
    final r = a.single;
    if (voidIt) {
      await customStatement('INSERT INTO changes VALUES(?,?,?,?,?)', [
        id,
        'void',
        why,
        null,
        now(),
      ]);
      return null;
    }
    final n = uid(), t = now();
    final Json b = jsonDecode(r['body']);
    check((b['manual'] == true) == (manual != null), '修订类型不一致');
    b.remove('result');
    b['index'] = 0;
    b['engine'] = b['scale']['schema_version'] == 2 ? 4 : 3;
    await customStatement(
      'INSERT INTO assessments VALUES(?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        n,
        r['visit'],
        r['scale_id'],
        r['version_id'],
        r['version'],
        t,
        manual == null ? null : t,
        manual == null
            ? jsonEncode(b)
            : manualBody(b['scale'], {...manual, 'node': b['node']}),
        r['assessed_at'],
        t,
        id,
        why,
      ],
    );
    if (manual != null) await replaceParent(n);
    return n;
  });
  // 删除未提交子草稿才会释放 one_revision 占位，不能动已提交的替代链。
  Future<void> discardRevisionDraft(String id) => transaction(() async {
    final count = await customUpdate(
      'DELETE FROM assessments WHERE id=? AND submitted IS NULL AND parent IS NOT NULL AND id NOT IN (SELECT original FROM changes)',
      variables: [Variable.withString(id)],
    );
    if (count != 1) throw StateError('只能放弃未提交的修订草稿');
  });
  static const tables = [
    'prefs',
    'patients',
    'encounters',
    'scales',
    'versions',
    'assessments',
    'changes',
  ];
  // 完整备份包含定义、偏好、草稿及变更记录，不包含设备密钥文件。
  Future<Json> snapshot() => transaction(
    () async => {
      'schema': 3,
      for (final t in tables) t: await rows('SELECT * FROM $t ORDER BY rowid'),
    },
  );
  Future<void> restore(Json data) => transaction(() async {
    check(data['schema'] == 3, '不兼容的备份');
    // 仅整库替换期间开放定义删除，重建保护和后续校验均受当前事务约束。
    await customStatement('DROP TRIGGER keep_definition');
    for (final t in tables.reversed) {
      await customStatement('DELETE FROM $t');
    }
    await customStatement(
      "CREATE TRIGGER keep_definition BEFORE DELETE ON versions BEGIN SELECT RAISE(ABORT,'immutable'); END",
    );
    for (final t in tables) {
      final names = (await rows('PRAGMA table_info($t)'))
          .map((r) => r['name'])
          .toList();
      for (final Json r in data[t]) {
        check(
          names.length == r.length && names.every(r.containsKey),
          '备份字段不一致',
        );
        await customStatement(
          "INSERT INTO $t VALUES(${List.filled(names.length, '?').join(',')})",
          names.map((n) => r[n]).toList(),
        );
      }
    }
    check(
      (await rows('PRAGMA foreign_key_check')).isEmpty &&
          (await rows('PRAGMA integrity_check')).single.values.first == 'ok',
      '数据库不完整',
    );
    for (final r in await rows('SELECT * FROM versions')) {
      final d = parseDefinition(r['definition']);
      check(
        versionId(d) == r['version_id'] &&
            d['scale_id'] == r['scale_id'] &&
            d['version'] == r['version'],
        '量表版本错误',
      );
    }
    // Zero scales is valid, but every catalog row and assessment must resolve.
    check(
      (await rows(
        'SELECT scale_id FROM scales WHERE NOT EXISTS (SELECT 1 FROM versions v WHERE v.scale_id=scales.scale_id)',
      )).isEmpty,
      '量表缺少定义',
    );
    for (final r in await rows(
      'SELECT a.*,v.definition FROM assessments a JOIN versions v USING(version_id)',
    )) {
      final b = jsonDecode(r['body']);
      check(
        canonical(b['scale']) == canonical(jsonDecode(r['definition'])) &&
            (r['submitted'] == null) == (b['result'] == null),
        '快照不匹配',
      );
    }
    for (final r in await rows('SELECT info FROM patients')) {
      check(jsonDecode(r['info']) is Json, '患者资料错误');
    }
  });
}

// 补录可只知部分分值，空维度键不能算作录入。保留手填结果和未记录状态。
String manualBody(Json d, Json m) {
  check(m['source'] is String && m['source'].trim().isNotEmpty, '请填写来源');
  final s = Session.start(d);
  s.answers.addAll(m['answers'] ?? {});
  final result = s.calculate();
  check(s.conflict == null, s.conflict ?? '');
  final dims = m['dimensions'] ?? {};
  if (d['schema_version'] == 2) {
    final names = (d['dimensions'] as List).cast<String>();
    check((dims as Map).keys.every(names.contains), '未知维度');
    check(
      m['total'] == null ||
          d['scoring_rules'] != 'dimensions_only' &&
              (d['items'] as List).any(
                (q) =>
                    q['scored'] != false &&
                    !['text', 'date'].contains(kindOf(q)),
              ),
      '此量表不生成总分',
    );
  }
  if (isGrade(d)) {
    check(
      m['total'] == null && dims.values.every((x) => x == null),
      '分级请直接选择等级',
    );
  } else if (d['scoring_rules'] == 'sum') {
    void checkRange(dynamic v, Iterable<Json> questions) {
      if (v == null) return;
      int low = 0, high = 0;
      final counts = <String, int>{};
      for (final q in questions) {
        if (q['scored'] == false || ['date', 'text'].contains(kindOf(q))) {
          continue;
        }
        if (kindOf(q) == 'count') {
          counts[q['id']] = q['maximum'];
          high += q['maximum'] as int;
          continue;
        }
        final scores =
            (measured(q) ? (q['bands'] as List).cast<Json>() : choices(d, q))
                .map((o) => o['score'] as int)
                .toList()
              ..sort();
        if (kindOf(q) == 'multi') {
          for (final score in scores) {
            if (score < 0) {
              low += score;
            } else {
              high += score;
            }
          }
        } else {
          if (q['when'] == null || scores.first < 0) low += scores.first;
          if (q['when'] == null || scores.last > 0) high += scores.last;
        }
      }
      // 同一计数项只能扣减一次，避免交叉约束重复收紧上限。
      for (final c in limits(d)) {
        final ids = (c['items'] as List).cast<String>();
        if (!ids.every(counts.containsKey)) continue;
        final sum = ids.fold<int>(0, (a, id) => a + counts[id]!);
        final cap = (c['maximum'] as num).floor();
        if (cap < sum) {
          high -= sum - cap;
          ids.forEach(counts.remove);
        }
      }
      check(
        v is num && v >= low && v <= high && v == v.truncate(),
        '请输入 $low 至 $high 范围内的整数',
      );
    }

    final questions = (d['items'] as List).cast<Json>();
    checkRange(m['total'], questions);
    for (final name in dims.keys) {
      check(d['dimensions'].contains(name), '未知维度');
      checkRange(dims[name], questions.where((q) => q['dimension'] == name));
    }
  }
  if (d['schema_version'] == 2) {
    check(
      result['total'] == null ||
          m['total'] == null ||
          result['total'] == m['total'],
      '总分与逐项评分不符',
    );
  }
  check(
    m['total'] != null ||
        dims.values.any((v) => v != null) ||
        s.answers.isNotEmpty,
    '至少录入一个分值或答案',
  );
  for (final value in [m['total'], ...dims.values]) {
    check(value == null || value is num && value.isFinite, '无效分数');
  }
  for (final i in result['items']) {
    if (i['option'] == null) i['reason'] = '未记录';
  }
  check(
    result['items'].where((i) => i['option'] != null).length ==
        s.answers.length,
    '请清除不适用的条目',
  );
  return jsonEncode({
    ...s.data,
    'manual': true,
    'node': m['node'] ?? '',
    'source': m['source'],
    'result': {
      ...result,
      'complete': false,
      'total': m['total'],
      'dimensions': dims,
    },
  });
}

bool validRecord(Json r) =>
    r['submitted'] != null && (r['status'] ?? 'valid') == 'valid';

extension RoundsStore on Store {
  // 同一次就诊的草稿与轮次引用一并创建，任一成员失败应整体回滚。
  Future<Json> beginRound(
    Json pack,
    String patient,
    String kind,
    String at,
    String date,
    String node, {
    String? visit,
  }) => transaction(() async {
    final entries = <String>[];
    for (final id in pack['ids']) {
      check(
        (await rows("SELECT v FROM prefs WHERE k=? AND v='1'", [
          'off.$id',
        ])).isEmpty,
        '组合包含停用量表',
      );
      final entry = await start(
        patient,
        kind,
        scaleId: id,
        visit: visit,
        assessed: at,
        encounterDate: date,
        node: node,
      );
      visit ??= (await rows('SELECT visit FROM assessments WHERE id=?', [
        entry,
      ])).single['visit'];
      entries.add(entry);
    }
    check(entries.isNotEmpty, '空组合');
    final run = {
      'name': pack['name'],
      'ids': pack['ids'],
      'patient': patient,
      'visit': visit,
      'time': at,
      'node': node,
      'entries': entries,
      'skip': [],
      'key': 'run.${uid()}',
    };
    await pref(run['key'] as String, jsonEncode(run));
    return run;
  });
}
