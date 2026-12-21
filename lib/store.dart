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
  int get schemaVersion => 2;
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
      await _schema();
    }),
    onUpgrade: (_, from, to) => transaction(() async {
      if (from != 1 || to != 2) throw StateError('未支持的迁移');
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
        if (d['version'] != r['version'] || d['scale_id'] != 'tiles') {
          throw StateError('旧量表不匹配');
        }
        await _insert(d, r['definition']);
      }
      await customStatement(
        "INSERT INTO assessments SELECT id,visit,'tiles','tiles@'||version,version,started,submitted,body FROM old_a ORDER BY rowid",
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
  Future<void> patient(String pid, String name) async {
    if (pid.trim().isEmpty) throw ArgumentError('PID');
    await customStatement('INSERT INTO patients VALUES(?,?,?)', [
      uid(),
      pid.trim(),
      name.trim(),
    ]);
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

  Future<List<Json>> catalog() async => [
    for (final r in await rows(
      'SELECT definition FROM versions v WHERE version=(SELECT MAX(version) FROM versions WHERE scale_id=v.scale_id) ORDER BY rowid',
    ))
      jsonDecode(r['definition']) as Json,
  ];
  Future<Json> active([String id = 'tiles']) async => jsonDecode(
    (await rows(
      'SELECT definition FROM versions WHERE scale_id=? ORDER BY version DESC LIMIT 1',
      [id],
    )).single['definition'],
  );
  Future<List<Json>> records([String? patient]) => rows(
    'SELECT a.*,e.kind,e.patient,p.pid,p.name FROM assessments a JOIN encounters e ON a.visit=e.id JOIN patients p ON e.patient=p.id ${patient == null ? "" : "WHERE p.id=?"} ORDER BY a.rowid DESC',
    [?patient],
  );
  Future<String> start(
    String patient,
    String kind, {
    String? visit,
    String scaleId = 'tiles',
    int? expected,
  }) => transaction(() async {
    final v = visit ?? uid(), id = uid(), stamp = now();
    if (visit == null) {
      await customStatement('INSERT INTO encounters VALUES(?,?,?,?)', [
        v,
        patient,
        kind,
        stamp,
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
      'INSERT INTO assessments VALUES(?,?,?,?,?,?,NULL,?)',
      [
        id,
        v,
        scaleId,
        versionId(scale),
        scale['version'],
        stamp,
        Session.start(scale).encode(),
      ],
    );
    return id;
  });
  Future<void> save(String id, Session s, {bool submit = false}) async {
    final json = s.encode(submit: submit);
    final count = await customUpdate(
      'UPDATE assessments SET body=?,submitted=? WHERE id=? AND submitted IS NULL AND version_id=? AND version_id IN (SELECT version_id FROM versions WHERE definition=?)',
      variables: [
        Variable.withString(json),
        Variable<String>(submit ? now() : null),
        Variable.withString(id),
        Variable.withString(versionId(s.scale)),
        Variable.withString(jsonEncode(s.scale)),
      ],
    );
    if (count != 1) throw StateError('记录不存在、已提交或定义不一致');
  }
}
