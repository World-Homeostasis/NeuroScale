typedef Results = Map<String, String>;
typedef Compute = Results Function(List<double> x);

class Field {
  final String label, unit;
  final double min, max;
  final bool optional, whole;
  final List<String> quick;
  final String initial;
  const Field(
    this.label,
    this.unit,
    this.max, {
    this.min = 0.000001,
    this.optional = false,
    this.whole = false,
    this.quick = const [],
    this.initial = '',
  });
}

class Mode {
  final String title;
  final List<Field> inputs;
  final Compute compute;
  final String? drugName;
  Mode(this.title, this.inputs, this.compute, {this.drugName});
  Results run(List<String> values) {
    if (values.length != inputs.length) throw const FormatException('输入项不完整');
    final x = <double>[];
    for (final (i, f) in inputs.indexed) {
      final s = values[i].trim();
      if (s.isEmpty) {
        x.add(double.nan);
        continue;
      }
      final v = double.tryParse(s);
      if (v == null ||
          !RegExp(r'^(?:[0-9]+\.?[0-9]*|\.[0-9]+)$').hasMatch(s) ||
          !v.isFinite ||
          v < f.min ||
          v > f.max ||
          f.whole && v != v.truncate()) {
        throw FormatException(
          '${f.label} 请填 ${fmt(f.min)}～${fmt(f.max)}${f.whole ? ' 的整数' : ''} ${f.unit}',
        );
      }
      x.add(v);
    }
    if (inputs.indexed.any((p) => !p.$2.optional && x[p.$1].isNaN)) return {};
    return compute(x);
  }
}

class Calc {
  final String group, name, formula, source, notice;
  final List<Mode> modes;
  final List<String> table;
  final String? selectionHint;
  int? initialMode(String? drugName) {
    if (drugName != null) {
      final i = modes.indexWhere((m) => m.drugName == drugName);
      if (i >= 0) return i;
    }
    return selectionHint == null ? 0 : null;
  }

  Calc(
    this.group,
    this.name,
    this.modes,
    this.formula,
    this.source, {
    this.selectionHint,
    this.notice = '',
    this.table = const [],
  });
}

String fmt(num n) {
  if (!n.isFinite) throw const FormatException('请核对输入');
  if (n != 0 && n.abs() < 0.001) return n.toStringAsExponential(4);
  return n.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
}

String pct(double v) => '${fmt(100 * v)}%';
const risk = '脑血管危险因素', drug = '临床用药', lab = '检验与代谢', er = '神内急诊';
const kg = Field('计量体重', 'kg', 350, min: 15);
const mg = Field('药物总量', 'mg', 100000);
const ml = Field('配制后总体积', 'mL', 10000);
const concentration = Field('药液浓度', 'mg/mL', 2000);
const bp = Field('收缩压', 'mmHg', 350, min: 30);
const sodium = Field('实测血钠', 'mmol/L', 220, min: 60);
const glucose = Field('血糖', 'mmol/L', 150);
int bottles(double ratio) => (ratio - ratio.round()).abs() < 1e-10 && ratio >= 1
    ? ratio.round()
    : ratio.ceil();
