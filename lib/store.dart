import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'session.dart';

String uid() => const Uuid().v4();
String now() => DateTime.now().toIso8601String();

class Store extends GeneratedDatabase {
  Store(super.executor);
  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys=ON'),
    onCreate: (_) => transaction(() async {
      for (final sql in [
        'CREATE TABLE patients(id TEXT PRIMARY KEY,pid TEXT NOT NULL UNIQUE COLLATE NOCASE,name TEXT NOT NULL)',
        'CREATE TABLE encounters(id TEXT PRIMARY KEY,patient TEXT NOT NULL REFERENCES patients(id),kind TEXT NOT NULL,started TEXT NOT NULL)',
        'CREATE INDEX by_patient ON encounters(patient)',
        'CREATE TABLE versions(version INTEGER PRIMARY KEY,definition TEXT NOT NULL)',
        'CREATE TABLE assessments(id TEXT PRIMARY KEY,visit TEXT NOT NULL REFERENCES encounters(id),version INTEGER NOT NULL REFERENCES versions(version),started TEXT NOT NULL,submitted TEXT,body TEXT NOT NULL)',
        'CREATE INDEX by_visit ON assessments(visit)',
        "CREATE TRIGGER freeze BEFORE UPDATE ON assessments WHEN OLD.submitted IS NOT NULL BEGIN SELECT RAISE(ABORT,'immutable'); END",
        'CREATE TABLE prefs(k TEXT PRIMARY KEY,v TEXT NOT NULL)',
      ]) {
        await customStatement(sql);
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
  Future<void> publish(Json def) => transaction(() async {
    final v = def['version'];
    final old = await rows('SELECT definition FROM versions WHERE version=?', [
      '$v',
    ]);
    if (old.isEmpty) {
      await customStatement('INSERT INTO versions VALUES(?,?)', [
        v,
        jsonEncode(def),
      ]);
    } else if (old.single['definition'] != jsonEncode(def)) {
      throw StateError('版本冲突');
    }
  });
  Future<Json> active() async => jsonDecode(
    (await rows(
      'SELECT definition FROM versions ORDER BY version DESC LIMIT 1',
    )).single['definition'],
  );
  Future<List<Json>> records([String? patient]) => rows(
    'SELECT a.*,e.kind,e.patient,p.pid,p.name FROM assessments a JOIN encounters e ON a.visit=e.id JOIN patients p ON e.patient=p.id ${patient == null ? "" : "WHERE p.id=?"} ORDER BY a.rowid DESC',
    [?patient],
  );
  Future<String> start(String patient, String kind, {String? visit}) =>
      transaction(() async {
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
        final scale = await active();
        await customStatement(
          'INSERT INTO assessments VALUES(?,?,?,?,NULL,?)',
          [id, v, scale['version'], stamp, Session.start(scale).encode()],
        );
        return id;
      });
  Future<void> save(String id, Session s, {bool submit = false}) async {
    final json = s.encode(submit: submit);
    final count = await customUpdate(
      'UPDATE assessments SET body=?,submitted=? WHERE id=? AND submitted IS NULL '
      'AND version IN (SELECT version FROM versions WHERE definition=?)',
      variables: [
        Variable.withString(json),
        Variable<String>(submit ? now() : null),
        Variable.withString(id),
        Variable.withString(jsonEncode(s.scale)),
      ],
    );
    if (count != 1) throw StateError('记录不存在、已提交或量表定义不一致');
  }
}
