import 'dart:math' as math;

import 'engine.dart';
import 'references.dart';

const glucoseFactor = 0.05551;
Mode lipid(bool si) {
  final u = si ? 'mmol/L' : 'mg/dL';
  final max = si ? 30.0 : 1160.0;
  return Mode(
    u,
    [
      Field('当前 LDL-C', u, max),
      Field(
        '目标 LDL-C',
        u,
        max,
        optional: true,
        quick: si ? ['1.4', '1.8', '2.6'] : ['54', '70', '100'],
      ),
      Field('治疗前 LDL-C', u, max, optional: true),
    ],
    (x) {
      final [now, target, old] = x;
      String alt(double v) =>
          si ? '${fmt(v / 0.02586)} mg/dL' : '${fmt(v * 0.02586)} mmol/L';
      return {
        if (target.isFinite)
          '仍需降低': now < target
              ? '0% · 低于目标值'
              : now == target
              ? '等于目标值，尚未低于目标'
              : pct(1 - target / now),
        if (old.isFinite)
          old >= now ? '实际降幅' : '实际升幅': pct((1 - now / old).abs()),
        if (old.isFinite && target.isFinite)
          '所需总降幅': pct(math.max(0, 1 - target / old)),
        if (!target.isFinite) '当前': alt(now),
        if (target.isFinite) '当前 / 目标': '${alt(now)} / ${alt(target)}',
        '加依折麦布估计': '${fmt(now * .8)} $u',
        '加 PCSK9 单抗估计': '${fmt(now * .4)}～${fmt(now * .5)} $u',
        '两类均新增估计': '${fmt(now * .8 * .4)}～${fmt(now * .8 * .5)} $u',
      };
    },
  );
}

final catalog = <Calc>[
  Calc(
    risk,
    'LDL-C 降幅与强度',
    [lipid(true), lipid(false)],
    '实际降幅 = 1 − 当前/治疗前；所需总降幅 = 1 − 目标/治疗前；剩余降幅 = 1 − 目标/当前。所需降幅最低为 0。mg/dL × 0.02586 = mmol/L。联合降幅估计 = 1 − (1−a)(1−b)。所需降幅为达到边界的数值，严格低于目标需超过此降幅。风险分层和基线降幅需分别核对。',
    refs([2, 3, 4, 41, 26]),
    notice: '目标按 < 比较，仍需另核相对治疗前的降幅。',
    table: [
      '预期 LDL-C 降幅 · 成人每日剂量 mg',
      '高强度 ≥50%　阿托伐他汀 40～80、瑞舒伐他汀 20。国内使用阿托伐他汀 80 mg 须谨慎。',
      '中强度 30～49%　阿托伐他汀 10～20、瑞舒伐他汀 5～10、辛伐他汀 20～40。',
      '低强度 <30%　辛伐他汀 10。',
      '叠加依折麦布约再降 20%；PCSK9 单抗约再降 50～60%。只对尚未使用的措施估算，个体反应有差异。',
      '示例 · 若他汀降 50%，加依折麦布合计约 60%；再加 PCSK9 单抗合计约 80～84%。',
    ],
  ),
  Calc(
    risk,
    '血压与 MAP',
    [
      Mode('平均动脉压', [bp, const Field('舒张压', 'mmHg', 250, min: 10)], (x) {
        if (x[0] <= x[1]) throw const FormatException('收缩压须高于舒张压');
        return {'MAP': '${fmt((x[0] + 2 * x[1]) / 3)} mmHg'};
      }),
      Mode('实际降幅', [
        const Field('原血压', 'mmHg', 350),
        const Field('当前血压', 'mmHg', 350),
      ], (x) => {x[0] >= x[1] ? '下降' : '上升': pct((1 - x[1] / x[0]).abs())}),
      Mode('按比例估计目标', [
        const Field('原血压', 'mmHg', 350),
        const Field('拟下降', '%', 99, min: 0),
      ], (x) => {'目标': '${fmt(x[0] * (1 - x[1] / 100))} mmHg'}),
    ],
    'MAP ≈ (收缩压 + 2 × 舒张压)/3，心率异常时精度下降。使用同一指标。降幅 = 1 − 当前/原值；目标 = 原值 × (1 − 降幅)。',
    refs([17]),
  ),
  Calc(
    risk,
    'BMI',
    [
      Mode('', [
        kg,
        const Field('身高', 'cm', 260, min: 80),
      ], (x) => {'BMI': '${fmt(x[0] / math.pow(x[1] / 100, 2))} kg/m²'}),
    ],
    '体重 kg / 身高 m²。成人体重指数。',
    refs([20]),
  ),
  Calc(
    risk,
    '吸烟包年',
    [
      Mode('', const [
        Field('平均每日', '支', 300, min: 0),
        Field('吸烟时长', '年', 110, min: 0),
      ], (x) => {'累计': '${fmt(x[0] * x[1] / 20)} 包年'}),
    ],
    '每日支数 ÷ 20 × 年数。仅用于卷烟。',
    refs([18, 28]),
  ),
  Calc(
    risk,
    '纯酒精摄入',
    [
      Mode('', const [
        Field('饮酒量', 'mL', 20000, min: 0),
        Field('酒精度', '%vol', 100, min: 0),
      ], (x) => {'约含乙醇': '${fmt(x[0] * x[1] * .008)} g'}),
    ],
    '饮品 mL × 酒精体积分数 × 约 0.8 g/mL。单一酒精度。',
    refs([19]),
  ),
  Calc(
    drug,
    '肌酐清除率',
    [
      for (final female in [false, true])
        for (final si in [true, false])
          Mode(
            '${female ? '女' : '男'} · ${si ? 'μmol/L' : 'mg/dL'}',
            [
              const Field('年龄', '岁', 120, min: 18, whole: true),
              kg,
              Field(
                '血清肌酐',
                si ? 'μmol/L' : 'mg/dL',
                si ? 4000 : 45,
                min: si ? 5 : .06,
              ),
            ],
            (x) => {
              'CrCl':
                  '${fmt((140 - x[0]) * x[1] * (female ? 0.85 : 1) / (72 * (si ? x[2] / 88.4 : x[2])))} mL/min',
            },
          ),
    ],
    'Cockcroft–Gault = (140 − 年龄) × kg ÷ (72 × Scr mg/dL)，女性 × 0.85。μmol/L ÷ 88.4 = mg/dL。非体表面积标化值。',
    refs([29, 6, 26]),
    selectionHint: '请选择性别和肌酐单位',
    notice: '限成人肾功能稳定期。请核对性别和计量体重，极端体型或水肿需另评估。',
  ),
  Calc(
    drug,
    '微量泵换算',
    [
      for (final reverse in [false, true])
        Mode(
          reverse ? '泵速 → 剂量' : '剂量 → 泵速',
          [
            kg,
            mg,
            ml,
            reverse
                ? const Field('泵速', 'mL/h', 3000)
                : const Field('剂量', 'μg/kg/min', 10000),
          ],
          (x) {
            final k = x[0] * 60 * x[2] / (1000 * x[1]);
            return reverse
                ? {'剂量': '${fmt(x[3] / k)} μg/kg/min'}
                : {'泵速': '${fmt(x[3] * k)} mL/h'};
          },
        ),
    ],
    '泵速 mL/h = μg/kg/min × kg × 60 × 配后 mL ÷ (总 mg × 1000)。反向按同式求剂量。',
    refs([21]),
  ),

  Calc(
    drug,
    '替罗非班微泵',
    [
      Mode(
        '两阶段泵速 · TREND 研究预填',
        [
          kg,
          const Field('配后浓度', 'μg/mL', 500, initial: '50'),
          const Field('负荷速率', 'μg/kg/min', 1, initial: '0.4'),
          const Field('维持速率', 'μg/kg/min', 1, initial: '0.1'),
        ],
        (x) {
          final [weight, conc, loading, maintenance] = x;
          final factor = weight * 60 / conc;
          return {
            '负荷流速': '${fmt(loading * factor)} mL/h',
            '维持流速': '${fmt(maintenance * factor)} mL/h',
            '负荷 30 分钟':
                '${fmt(loading * factor / 2)} mL · ${fmt(weight * loading * 30 / 1000)} mg',
            '负荷每分钟': '${fmt(loading * weight)} μg/min',
          };
        },
      ),
      Mode(
        '维持 · 按已核定剂量',
        [
          kg,
          const Field('维持剂量', 'μg/kg/min', 1),
          const Field('配后实际浓度', 'μg/mL', 500),
        ],
        (x) => {
          '泵速': '${fmt(x[0] * x[1] * 60 / x[2])} mL/h',
          '每小时': '${fmt(x[0] * x[1] * .06)} mg',
        },
      ),
      Mode(
        '负荷 · 按已核定总剂量',
        [
          kg,
          const Field('负荷量', 'μg/kg', 100),
          const Field('配后实际浓度', 'μg/mL', 500),
        ],
        (x) => {
          '总量': '${fmt(x[0] * x[1])} μg',
          '对应体积': '${fmt(x[0] * x[1] / x[2])} mL',
        },
      ),
    ],
    '两阶段流速 (mL/h) = 速率 (μg/kg/min) × 体重 (kg) × 60 ÷ 配后浓度 (μg/mL)。负荷阶段体积按 30 min 计算。单独按负荷总量换算时，体积 = kg × μg/kg ÷ μg/mL。\nTREND 纳入发病 24 h 内的非心源性缺血性卒中、NIHSS 4～20 分患者，研究方案为前 30 min 0.4 μg/kg/min，随后 0.1 μg/kg/min，研究总时长 72 h。不能直接推广到其他人群。\nAHA/ASA 2026 指南指出，静脉替罗非班改善急性缺血性卒中临床结局的疗效尚未确立。此处不预设疗程、停药或双抗桥接。',
    refs([55, 59, 24, 21, 53]),
    notice:
        '本院预设 10 mg/200 mL（50 μg/mL），请核对实物。研究参数仅供换算，非卒中常规推荐。先核出血风险、血小板和肾功能。',
    table: [
      '研究参考　前 30 min 0.4 μg/kg/min，随后 0.1 μg/kg/min。点预填数值可直接改写。',
      '单位核对　固定 40 μg/min 在 50 μg/mL 下为 48 mL/h，与按体重计量不同。',
      '同浓度下 5 mg 对应 100 mL。药品包装总量不等于负荷量。',
      '替格瑞洛为口服药，不能代入本计算器。',
    ],
  ),
  Calc(
    drug,
    '糖皮质激素等效',
    [
      for (final e in steroids.entries)
        Mode(
          '原药 · ${e.key}',
          const [Field('原药剂量', 'mg', 5000)],
          (x) => {
            for (final d in steroids.entries)
              if (d.key != e.key) d.key: '${fmt(x[0] * d.value / e.value)} mg',
          },
          drugName: e.key,
        ),
    ],
    '等效 mg = 原药 mg × 目标药基准量 ÷ 原药基准量。氢化可的松 20 ≈ 泼尼松 5 ≈ 泼尼松龙 5 ≈ 甲泼尼龙 4 ≈ 地塞米松 0.75 mg。',
    refs([9]),
    selectionHint: '请选择原药',
    notice: '仅全身抗炎效力近似换算，不适用于局部制剂、冲击或停药方案。',
  ),
  Calc(
    drug,
    '静丙用量与瓶数',
    [
      Mode(
        '',
        [
          kg,
          const Field('已核定日剂量', 'g/kg/日', 5),
          const Field('疗程', '日', 60, whole: true),
          const Field('每瓶含量', 'g', 100, quick: ['2.5', '5', '10']),
        ],
        (x) {
          final daily = x[0] * x[1], n = bottles(daily / x[3]);
          return {
            '每日': '${fmt(daily)} g · $n 瓶',
            '全程': '${fmt(daily * x[2])} g · ${n * x[2].toInt()} 瓶',
          };
        },
      ),
    ],
    '每日克数 = kg × g/kg/日；每日瓶数向上取整，总量与瓶数分别乘天数。按固定日量、同规格、余液不跨日估算。',
    refs([10, 35]),
    notice: '输入每日剂量，勿填疗程总剂量。整瓶数仅供备药，不据此增加剂量。',
  ),
  Calc(
    drug,
    '体重给药与规格',
    [
      Mode(
        '',
        [
          kg,
          const Field('单次剂量', 'mg/kg', 5000),
          const Field('每支含量', 'mg', 100000),
          const Field('每支体积', 'mL', 5000, optional: true),
        ],
        (x) {
          final total = x[0] * x[1];
          return {
            '单次': '${fmt(total)} mg',
            '备药': '${bottles(total / x[2])} 支',
            if (x[3].isFinite) '对应体积': '${fmt(total / x[2] * x[3])} mL',
          };
        },
      ),
    ],
    '单次总量 = kg × mg/kg；总量 ÷ 每支 mg × 每支 mL = 体积。按单次用量向上取整备药。',
    refs([30]),
    notice: '仅做换算，另核药品剂量上限。',
  ),
  Calc(
    drug,
    '补钾 · 氯化钾',
    [
      for (final reverse in [false, true])
        Mode(
          reverse ? '浓缩液体积 → 钾量' : '已定钾量 → 原液体积',
          [
            reverse
                ? const Field('氯化钾原液', 'mL', 500)
                : const Field('已核定钾量', 'mmol', 500),
            const Field('原液质量体积浓度', '%', 30, quick: ['10', '15']),
          ],
          (x) {
            final g = reverse ? x[0] * x[1] / 100 : x[0] * .0745;
            return {
              if (reverse)
                '钾量': '${fmt(g / .0745)} mmol'
              else
                '需取原液': '${fmt(g * 100 / x[1])} mL',
              '氯化钾': '${fmt(g)} g',
            };
          },
        ),
    ],
    '仅 KCl，按 149 mg ≈ 2 mmol K⁺，1 mmol K⁺ = 1 mEq。百分浓度为每 100 mL 所含克数。结果为配液取量，不估算体内缺钾量。',
    refs([8]),
    notice: '浓氯化钾严禁直接静推，须稀释。先核血钾、尿量、肾功能、终浓度及输注速度。',
  ),
  Calc(
    drug,
    '补液 · 日常维持',
    [
      Mode(
        '成人常规维持估算',
        const [Field('计量体重（肥胖者用理想体重）', 'kg', 350, min: 15)],
        (x) => {
          if (x[0] > 100) '核对体重': '估算范围上端超过 3 L/日，肥胖者请勿按实际体重直接套算',
          '总水量': '${fmt(25 * x[0])}～${fmt(30 * x[0])} mL/日',
        },
      ),
      Mode('已定输液量 → 速度', const [
        Field('计划输液量', 'mL', 30000),
        Field('输注时长', 'h', 168),
      ], (x) => {'输速': '${fmt(x[0] / x[1])} mL/h'}),
    ],
    'NICE CG174 成人常规维持初估 25～30 mL/kg/日，须扣除其他途径摄入。肥胖者用理想体重。已定量 ÷ 时长 = 输速。',
    refs([7]),
    notice: '常规维持时肥胖者按理想体重，取较低范围。不含复苏或额外丢失。高龄、心肾功能异常、脑水肿或钠紊乱需个体评估。',
  ),
  Calc(
    lab,
    '高血糖校正血钠',
    [
      for (final si in [true, false])
        Mode(
          si ? '血糖 mmol/L' : '血糖 mg/dL',
          [sodium, si ? glucose : const Field('血糖', 'mg/dL', 2700)],
          (x) {
            final g = si ? x[1] / glucoseFactor : x[1];
            if (g < 100) throw const FormatException('仅用于高血糖，血糖须 ≥100 mg/dL');
            return {'校正钠': '${fmt(x[0] + 1.6 * (g - 100) / 100)} mmol/L'};
          },
        ),
    ],
    'Katz 估算 = 实测 Na + 1.6 × (血糖 mg/dL − 100)/100。血糖 mmol/L ÷ 0.05551 得 mg/dL。极重度高血糖时偏差可增大。',
    refs([12, 26]),
  ),
  Calc(
    lab,
    '血浆渗透压',
    [
      Mode(
        '',
        [
          sodium,
          glucose,
          const Field('尿素', 'mmol/L', 200, optional: true, min: 0),
        ],
        (x) => {
          '有效': '${fmt(2 * x[0] + x[1])} mOsm/kg',
          if (x[2].isFinite) '总渗透压': '${fmt(2 * x[0] + x[1] + x[2])} mOsm/kg',
        },
      ),
    ],
    '有效 = 2 × 实测钠 + 葡萄糖；总量再加尿素。均用 mmol/L，不能直接填 BUN mg/dL 或校正钠。为估算值。',
    refs([23]),
  ),
  Calc(
    lab,
    '简易血气分析',
    [
      Mode(
        'AG 与白蛋白校正',
        [
          sodium,
          const Field('氯', 'mmol/L', 200),
          bicarb,
          const Field('白蛋白', 'g/L', 80, optional: true),
        ],
        (x) {
          final ag = x[0] - x[1] - x[2];
          return {
            'AG': '${fmt(ag)} mmol/L',
            if (x[3].isFinite)
              '校正 AG': '${fmt(ag + 2.5 * (4 - x[3] / 10))} mmol/L',
          };
        },
      ),
      Mode(
        'Winter · 代谢性酸中毒',
        [bicarb],
        (x) => {
          '预计 PaCO₂': '${fmt(1.5 * x[0] + 6)}～${fmt(1.5 * x[0] + 10)} mmHg',
        },
      ),
      Mode('氧合指数 P/F', const [
        Field('PaO₂', 'mmHg', 800),
        Field('FiO₂', '%', 100, min: 21, quick: ['21', '40', '100']),
      ], (x) => {'P/F': '${fmt(100 * x[0] / x[1])} mmHg'}),
    ],
    'AG = Na − Cl − HCO₃（不含钾）；校正 AG = AG + 2.5 × (4 − 白蛋白 g/dL)。Winter 预计 PaCO₂ = 1.5 × HCO₃ + 8 ± 2，仅原发代谢性酸中毒。P/F = PaO₂ ÷ FiO₂ 小数。',
    refs([11, 15, 16]),
  ),

  Calc(
    lab,
    '检验单位换算',
    [
      for (final (name, a, b, factor) in units)
        for (final reverse in [false, true])
          Mode(
            '$name · ${reverse ? b : a} → ${reverse ? a : b}',
            [Field(name, reverse ? b : a, 1000000, min: 0)],
            (x) => {
              name:
                  '${fmt(reverse ? x[0] / factor : x[0] * factor)} ${reverse ? a : b}',
            },
          ),
    ],
    "${units.map((u) => '${u.$1}：${u.$2} × ${u.$4} = ${u.$3}').join('\n')}"
        '\n反向换算除以相同系数。同型半胱氨酸按分子量 135.19。',
    refs([26, 32, 33, 31]),
  ),
  Calc(
    lab,
    '质量、浓度与体积',
    [
      Mode('质量 → 体积', [
        mg,
        concentration,
      ], (x) => {'体积': '${fmt(x[0] / x[1])} mL'}),
      Mode('体积 → 质量', [
        ml,
        concentration,
      ], (x) => {'质量': '${fmt(x[0] * x[1])} mg'}),
      Mode(
        '质量与体积 → 浓度',
        [mg, ml],
        (x) => {
          '浓度': '${fmt(x[0] / x[1])} mg/mL',
          '质量体积比': '${fmt(x[0] / x[1] / 10)}%',
        },
      ),
      Mode('百分浓度 → mg/mL', const [
        Field('质量体积百分比', '%', 150),
      ], (x) => {'浓度': '${fmt(x[0] * 10)} mg/mL'}),
      for (final u in ['g', 'mg', 'μg'])
        Mode('质量换算 · $u', [Field('质量', u, 10000000)], (x) {
          final m =
              x[0] *
              (u == 'g'
                  ? 1000
                  : u == 'μg'
                  ? 0.001
                  : 1);
          return {
            '克': '${fmt(m / 1000)} g',
            '毫克': '${fmt(m)} mg',
            '微克': '${fmt(m * 1000)} μg',
          };
        }),
    ],
    'mg = mg/mL × mL。1% (g/100 mL) = 10 mg/mL。1 g = 1000 mg = 1 000 000 μg。',
    refs([30]),
  ),
  Calc(
    er,
    '脑出血量 ABC/2',
    [
      Mode('直接输入高度', const [
        axisA,
        axisB,
        Field('血肿高度 C', 'cm', 25),
      ], (x) => volume(x[0], x[1], x[2])),
      Mode('按层数与层距', const [
        axisA,
        axisB,
        Field('有效层数', '层', 1000),
        Field('连续层距', 'mm', 20),
      ], (x) => volume(x[0], x[1], x[2] * x[3] / 10)),
    ],
    '多田近似法 ABC/2。最大血肿层长径 A、同层垂直径 B、高度 C 均用 cm。C ≈ 有效层数 × 层距 mm ÷ 10。',
    refs([14]),
    notice: '仅估算近椭球形脑实质血肿，不含脑室积血。',
  ),
  for (final alte in [true, false])
    Calc(
      er,
      alte ? '阿替普酶溶栓' : '替奈普酶溶栓',
      [
        Mode('', [kg], (x) {
          final dose = math.min(x.first, 100.0) * (alte ? 0.9 : .25);
          return {
            '总量': '${fmt(dose)} mg',
            if (alte) ...{
              '首分钟 10%': '${fmt(dose * .1)} mg',
              '其余 60 分钟静滴': '${fmt(dose * .9)} mg',
            } else
              '给药方式': '单次静脉团注',
          };
        }),
      ],
      alte
          ? '0.9 mg/kg，上限 90 mg。10% 于首分钟静注，余量 1 小时滴完。'
          : '0.25 mg/kg，上限 25 mg，静脉团注。按指南连续体重公式，非分档制剂用量表。',
      refs([1]),
      notice: alte
          ? '仅符合静脉溶栓条件的成人缺血性卒中。先核影像、时间窗、禁忌及具体制剂，勿用于心梗。'
          : '仅成人缺血性卒中连续体重公式，不适用按体重分档制剂。先核影像、时间窗和禁忌，勿用于心梗。',
    ),
];
const bicarb = Field('HCO₃⁻', 'mmol/L', 80);
const axisA = Field('最大长径 A', 'cm', 25);
const axisB = Field('同层垂直径 B', 'cm', 25);
Results volume(double a, double b, double c) {
  if (b > a || c > 25) throw const FormatException('核对长短径、层距及单位');
  return {'血肿约': '${fmt(a * b * c / 2)} mL'};
}

const steroids = {
  '氢化可的松': 20.0,
  '泼尼松': 5.0,
  '泼尼松龙': 5.0,
  '甲泼尼龙': 4.0,
  '地塞米松': .75,
};
const units = [
  ('血糖', 'mg/dL', 'mmol/L', glucoseFactor),
  ('肌酐', 'mg/dL', 'μmol/L', 88.4),
  ('TC/LDL/HDL', 'mg/dL', 'mmol/L', .02586),
  ('甘油三酯', 'mg/dL', 'mmol/L', .01129),
  ('尿酸', 'mg/dL', 'μmol/L', 59.48),
  ('同型半胱氨酸', 'μmol/L', 'mg/L', .13519),
  ('维生素 B12', 'pg/mL', 'pmol/L', .738),
  ('叶酸', 'ng/mL', 'nmol/L', 2.266),
];
