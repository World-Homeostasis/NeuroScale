import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/calc/catalog.dart';
import 'package:neuroscale/calc/screens.dart';
import 'package:neuroscale/calc/engine.dart';
import 'package:neuroscale/drugs/screens.dart' show relatedCalculator;

Results run(String name, String values, [int i = 0]) => catalog
    .singleWhere((c) => c.name.startsWith(name))
    .modes[i]
    .run(values.split(','));
void main() {
  test('audit: exact targets, glucose threshold and maintenance volume', () {
    expect(run('LDL', '1.4,1.4,3')['仍需降低'], contains('尚未低于'));
    expect(run('LDL', '1.39,1.4,3')['仍需降低'], contains('0%'));
    expect(run('LDL', '70,70,', 1)['仍需降低'], contains('尚未低于'));
    for (final mg in [100, 150, 300, 500]) {
      final si = run('检验', mg.toString()).values.single.split(' ').first;
      expect(run('高血', '130,$si'), run('高血', '130,$mg', 1));
    }
    expect(run('补液', '140').keys.first, '核对体重');
    expect(run('补液', '60').containsKey('核对体重'), false);
  });
  test('audit: drug mapping is formulation specific', () {
    expect(relatedCalculator('人免疫球蛋白'), isNull);
    expect(relatedCalculator('静注人免疫球蛋白（pH4）'), '静丙用量与瓶数');
    final calc = catalog.singleWhere((c) => c.name == '糖皮质激素等效');
    for (final name in steroids.keys) {
      expect(relatedCalculator(name), calc.name);
      expect(calc.modes[calc.initialMode(name)!].title, '原药 · $name');
    }
    expect(calc.initialMode(null), isNull);
    expect(calc.initialMode('未知'), isNull);
  });
  testWidgets('audit: CrCl requires selection on entry and after clearing', (
    t,
  ) async {
    final calc = catalog.singleWhere((c) => c.name == '肌酐清除率');
    await t.pumpWidget(MaterialApp(home: Calculator(calc)));
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.byType(DropdownButton<int>));
    await t.pumpAndSettle();
    await t.tap(find.text('女 · mg/dL').last);
    await t.pumpAndSettle();
    for (final (i, v) in ['60', '72', '1'].indexed) {
      await t.enterText(find.byType(TextField).at(i), v);
    }
    await t.pumpAndSettle();
    expect(find.textContaining('68 mL/min'), findsOneWidget);
    await t.tap(find.byTooltip('清空'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  test('tirofiban rate, dose and formulation are distinct', () {
    final v = run('替罗', '60,50,0.4,0.1');
    expect(v['负荷流速'], '28.8 mL/h');
    expect(v['维持流速'], '7.2 mL/h');
    expect(v['负荷每分钟'], '24 μg/min');
    expect(v['负荷 30 分钟'], '14.4 mL · 0.72 mg');
    expect(run('替罗', '60,100,0.4,0.1')['负荷流速'], '14.4 mL/h');
    expect(() => run('替罗', '60,50,40,0.1'), throwsFormatException);
    expect(run('替罗', '60,,0.4,0.1'), isEmpty);
    expect(relatedCalculator('替格瑞洛'), isNull);
    expect(relatedCalculator('盐酸替罗非班氯化钠注射液'), '替罗非班微泵');
  });
  testWidgets('weight alone, select to replace, reset defaults', (t) async {
    final calc = catalog.singleWhere((c) => c.name == '替罗非班微泵');
    await t.pumpWidget(MaterialApp(home: Calculator(calc)));
    final inputs = find.byType(TextField);
    await t.enterText(inputs.first, '60');
    await t.pumpAndSettle();
    expect(find.textContaining('28.8 mL/h'), findsOneWidget);
    expect(find.textContaining('7.2 mL/h'), findsOneWidget);
    await t.tap(inputs.at(1));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(inputs.at(1)).controller!.selection.textInside('50'),
      '50',
    );
    await t.enterText(inputs.at(1), '100');
    await t.pumpAndSettle();
    expect(find.textContaining('14.4 mL/h'), findsOneWidget);
    await t.tap(find.byTooltip('清空'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(inputs.at(1)).controller!.text, '50');
    expect(find.text('输入后实时计算'), findsOneWidget);
  });

  test('required inputs never default to zero, all modes cite sources', () {
    expect(catalog.length, 21);
    for (final c in catalog) {
      expect(c.source, contains('https://'));
      expect(c.formula, isNotEmpty);
      for (final m in c.modes) {
        final x = List.filled(m.inputs.length, '');
        expect(m.run(x), isEmpty);
        for (final v in [
          '-1',
          'NaN',
          'Infinity',
          '0x20',
          '1e40',
          '9999999999',
        ]) {
          x[0] = v;
          expect(() => m.run(x), throwsFormatException);
        }
      }
    }
  });
  test('LDL separates achieved and incremental change', () {
    final v = run('LDL', '2,1.4,4');
    expect(v['仍需降低'], '30%');
    expect(v['实际降幅'], '50%');
    expect(v['所需总降幅'], '65%');
    expect(v['两类均新增估计'], '0.64～0.8 mmol/L');
    expect(run('LDL', '1,1.8,').containsKey('实际降幅'), false);
    expect(run('LDL', '100,,', 1)['当前'], '2.586 mmol/L');
    expect(run('LDL', '3,,2')['实际升幅'], '50%');
  });
  test('risk calculations', () {
    expect(run('血压', '120,75')['MAP'], '90 mmHg');
    expect(run('血压', '200,160', 1)['下降'], '20%');
    expect(run('血压', '200,20', 2)['目标'], '160 mmHg');
    expect(() => run('血压', '70,80'), throwsFormatException);
    expect(run('BMI', '81,180')['BMI'], '25 kg/m²');
    expect(run('吸烟', '30,20')['累计'], '30 包年');
    expect(run('纯酒', '500,5')['约含乙醇'], '20 g');
  });
  test('CrCl units and sex', () {
    for (final i in [0, 1, 2, 3]) {
      expect(
        run('肌酐', '60,72,${i.isEven ? 88.4 : 1}', i)['CrCl'],
        i < 2 ? '80 mL/min' : '68 mL/min',
      );
    }
    expect(() => run('肌酐', '60,72,0'), throwsFormatException);
  });
  test('drug units, pump reverse, single-use vials', () {
    expect(run('微量', '60,30,50,0.5')['泵速'], '3 mL/h');
    expect(run('微量', '60,30,50,3', 1)['剂量'], '0.5 μg/kg/min');
    expect(run('替罗', '60,0.1,50', 1)['泵速'], '7.2 mL/h');
    expect(run('替罗', '60,10,50', 2)['对应体积'], '12 mL');
    expect(run('糖皮', '20')['地塞米松'], '0.75 mg');
    expect(run('静丙', '61,0.4,5,5')['全程'], '122 g · 25 瓶');
    expect(() => run('静丙', '61,0.4,1.5,5'), throwsFormatException);
    expect(run('体重', '60,2,50,2')['对应体积'], '4.8 mL');
    expect(run('补钾', '20,10')['需取原液'], '14.9 mL');
    expect(run('补钾', '14.9,10', 1)['钾量'], '20 mmol');
    expect(run('补液', '60')['总水量'], '1500～1800 mL/日');
    expect(run('补液', '500,4', 1)['输速'], '125 mL/h');
  });
  test('labs and blood gas', () {
    expect(run('高血', '130,300', 1)['校正钠'], '133.2 mmol/L');
    expect(run('血浆', '140,6,4')['总渗透压'], '290 mOsm/kg');
    expect(run('血浆', '140,6,').length, 1);
    expect(run('简易', '140,104,24,20')['校正 AG'], '17 mmol/L');
    expect(run('简易', '12', 1)['预计 PaCO₂'], '24～28 mmHg');
    expect(run('简易', '90,30', 2)['P/F'], '300 mmHg');
    expect(() => run('简易', '90,0.3', 2), throwsFormatException);
    for (final (i, k) in [
      0.05551,
      88.4,
      0.02586,
      0.01129,
      59.48,
      0.13519,
      0.738,
      2.266,
    ].indexed) {
      expect(
        run('检验', '100', i * 2).values.first,
        startsWith('${fmt(100 * k)} '),
      );
      expect(
        run('检验', '${100 * k}', i * 2 + 1).values.first,
        startsWith('100 '),
      );
    }
    expect(run('质量', '10', 3)['浓度'], '100 mg/mL');
    expect(run('质量', '1', 4)['微克'], '1000000 μg');
  });
  test('stroke volume, split doses and caps', () {
    expect(run('脑出', '5,3,4')['血肿约'], '30 mL');
    expect(run('脑出', '5,3,8,5', 1)['血肿约'], '30 mL');
    expect(run('阿替', '60')['总量'], '54 mg');
    expect(run('阿替', '120').values, ['90 mg', '9 mg', '81 mg']);
    expect(run('替奈', '60')['总量'], '15 mg');
    expect(run('替奈', '120')['总量'], '25 mg');
    expect(relatedCalculator('阿替普酶'), '阿替普酶溶栓');
  });
  testWidgets('phone: quick target, clear, source, switch unit and exit', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CalcHome())));
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('LDL-C 降幅与强度'));
    await t.enterText(find.byType(TextField).first, '2');
    await t.pumpAndSettle();
    await tap(find.text('1.4'));
    expect(find.textContaining('仍需降低　30%'), findsOneWidget);
    await tap(find.byTooltip('清空'));
    expect(find.text('输入后实时计算'), findsOneWidget);
    await tap(find.byTooltip('公式与来源'));
    expect(find.text('依据'), findsOneWidget);
    Navigator.of(t.element(find.text('依据'))).pop();
    await t.pumpAndSettle();
    await tap(find.byType(DropdownButton<int>));
    await tap(find.text('mg/dL').last);
    await t.enterText(find.byType(TextField).first, '100');
    await t.pumpAndSettle();
    expect(find.textContaining('2.586 mmol/L'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(find.text('LDL-C 降幅与强度'));
    expect(find.text('输入后实时计算'), findsOneWidget);
  });
}
