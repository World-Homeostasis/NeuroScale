import 'package:material_ui/material_ui.dart';

import 'engine.dart';
import 'catalog.dart';

class CalcHome extends StatelessWidget {
  const CalcHome({super.key});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
      children: [
        for (final group in [risk, drug, lab, er]) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Text(
              group,
              style: t.textTheme.titleSmall?.copyWith(
                color: t.colorScheme.primary,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (c, b) {
              final cols = b.maxWidth > 660
                  ? 3
                  : b.maxWidth < 300 ||
                        MediaQuery.textScalerOf(c).scale(14) > 19
                  ? 1
                  : 2;
              return Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final item in catalog.where((a) => a.group == group))
                    SizedBox(
                      width: (b.maxWidth - 8 * (cols - 1)) / cols,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => openCalc(c, item),
                        child: Text(item.name),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

Future<void> openCalc(BuildContext c, Calc calc, {String? drugName}) =>
    Navigator.push(
      c,
      MaterialPageRoute(builder: (_) => Calculator(calc, drugName: drugName)),
    );

class Calculator extends StatefulWidget {
  final Calc calc;
  final String? drugName;
  const Calculator(this.calc, {super.key, this.drugName});
  @override
  State<Calculator> createState() => _CalculatorState();
}

class _CalculatorState extends State<Calculator> {
  int? index;
  List<TextEditingController> inputs = [];
  Mode? get mode => index == null ? null : widget.calc.modes[index!];
  @override
  void initState() {
    super.initState();
    index = widget.calc.initialMode(widget.drugName);
    reset();
  }

  void reset() {
    for (final c in inputs) {
      c.dispose();
    }
    inputs = [
      for (final f in mode?.inputs ?? const <Field>[])
        TextEditingController(text: f.initial),
    ];
  }

  @override
  void dispose() {
    for (final c in inputs) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calc = widget.calc, t = Theme.of(context);
    final mode = this.mode;
    Results results = {};
    String? error;
    try {
      if (mode != null) results = mode.run(inputs.map((c) => c.text).toList());
    } on FormatException catch (e) {
      error = e.message;
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(calc.name),
        actions: [
          IconButton(
            tooltip: '清空',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() {
              if (calc.selectionHint != null &&
                  index != calc.initialMode(widget.drugName)) {
                FocusScope.of(context).unfocus();
                index = calc.initialMode(widget.drugName);
                reset();
              } else if (mode != null) {
                for (final (i, c) in inputs.indexed) {
                  c.text = mode.inputs[i].initial;
                }
              }
            }),
          ),
          IconButton(
            tooltip: '公式与来源',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              useSafeArea: true,
              builder: (_) => ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 36),
                children: [
                  Text('公式与适用范围', style: t.textTheme.titleMedium),
                  SelectableText(calc.formula),
                  if (calc.notice.isNotEmpty) Text(calc.notice),
                  const SizedBox(height: 14),
                  Text('依据', style: t.textTheme.titleMedium),
                  SelectableText(calc.source),
                  const Text('结果为近似值。输入范围仅用于拦截误输，不代表安全剂量。'),
                ],
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, size) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: size.maxHeight * .4),
                child: SingleChildScrollView(
                  key: ValueKey((index, error != null, results.length)),
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (results.isEmpty)
                          Text(
                            error ??
                                (mode == null
                                    ? calc.selectionHint!
                                    : '输入后实时计算'),
                            style: TextStyle(
                              color: error == null
                                  ? t.colorScheme.onPrimaryContainer
                                  : t.colorScheme.error,
                            ),
                          ),
                        for (final (i, e) in results.entries.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              '${e.key}　${e.value}',
                              style:
                                  (i == 0
                                          ? t.textTheme.titleLarge
                                          : t.textTheme.bodyMedium)
                                      ?.copyWith(
                                        color: t.colorScheme.onPrimaryContainer,
                                      ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  key: ValueKey(index),
                  padding: const EdgeInsets.all(14),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    if (calc.modes.length > 1)
                      DropdownButton<int>(
                        isExpanded: true,
                        value: index,
                        hint: calc.selectionHint == null
                            ? null
                            : Text(calc.selectionHint!),
                        items: [
                          for (final (i, m) in calc.modes.indexed)
                            DropdownMenuItem(value: i, child: Text(m.title)),
                        ],
                        onChanged: (v) {
                          if (v != null && v != index) {
                            FocusScope.of(context).unfocus();
                            setState(() {
                              index = v;
                              reset();
                            });
                          }
                        },
                      ),
                    if (calc.notice.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          calc.notice,
                          style: t.textTheme.bodySmall?.copyWith(
                            color: t.colorScheme.error,
                          ),
                        ),
                      ),
                    if (mode != null)
                      for (final (i, f) in mode.inputs.indexed) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: TextField(
                            controller: inputs[i],
                            onTap: f.initial.isEmpty
                                ? null
                                : () {
                                    final c = inputs[i];
                                    c.selection = TextSelection(
                                      baseOffset: 0,
                                      extentOffset: c.text.length,
                                    );
                                  },
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textInputAction: i == inputs.length - 1
                                ? TextInputAction.done
                                : TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: f.label + (f.optional ? '（选填）' : ''),
                              suffixText: f.unit,
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        if (f.quick.isNotEmpty)
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final v in f.quick)
                                ActionChip(
                                  label: Text(v),
                                  onPressed: () => setState(() {
                                    inputs[i].text = v;
                                  }),
                                ),
                            ],
                          ),
                      ],
                    if (calc.table.isNotEmpty) ...[
                      const Divider(),
                      for (final s in calc.table)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(s),
                        ),
                    ],
                    const SizedBox(height: 12),
                    const Text('仅本次计算，退出后清空。切换模式会清空输入。'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
