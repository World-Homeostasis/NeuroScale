// 0.9.x 及更早定义的兼容规则。摘要覆盖除本地 ID 以外的整个定义（含版本）。
// 仅识别已核对的旧内容。不能凭伪造的 ID、许可或题号启用特殊逻辑。
part of 'definition.dart';

const _known = {
  "12ce6f68194a5eba123c7ba7ae4157c1ebe7356f986390ed50039682b1162328":
      "ns_mgadl",
  "38513c90f4b71cb12b43b00a71d2ade2086fa1f280fe4ce047e73afe85ef9c9a": "ns_qmg",
  "183b512e496fa845c8f11191a0d796113ac0f668401d4bf2eff29cb71c15fe50": "ns_als",
  "61d08c9b84c66b0e7ed9dbce05866fc694613c4fba752ce389e2cdc5af61ffd2":
      "ns_nihss",
  "015c31c048edf1754a5090262e6e68a2dbfdaf3ac97260903229bc9e04f3b41e":
      "ns_ais_aps",
  "dbbf2093704d6645038cde0c408d7e6a75274e7b23a8668b6b6562d27f2fb9a6":
      "ns_ich_aps_a",
  "c4f59c25ea8a5df9d33bf2cdd79d4fce3acfac40d65a99be1ee3ba40c9cad98f":
      "ns_ich_aps_b",
  "823b34ea3cc5e781ba4b92fed6c7d871efc5bd1a4bcf430987d49ec75cf3a20c": "ns_hy",
  "36245dabe66a8881d89afe9f554a22f3573a0228489eb6274257871b34e31609": "ns_mas",
  "a198579864ec013effc00b8116e9e153b029016464eb4e9bc67694e1dcdd749b": "ns_mrs",
  "da0e0a2c17d283b477fa105bd36c436c61708856bf71ed902c7b0249d0446602": "ns_gcs",
  "1822bb72ca67690e3ac785a1685dd963d20dbf7146d9c39889fd22ae3d29f13e": "ns_four",
  "ad76b5e5ff6bc15d5d44c5d00d1c0c38b88425b41dfa03a867971170137e95b3":
      "ns_abcd2",
  "aded8fdb5eec353e48c4d5c3f9693677d77e32dc83ee36fefbdfb4a1adf4b937": "ns_ich",
  "0e65c490a80e5631614cafe4fa1c3c3c341a8675a13563dfcfe10309901040c7":
      "ns_aspects",
  "b5c370f8ae4bf4af1ffd45fb4e27b6ee25ab81dc6681ba442f646804eefcf5fd": "ns_vasc",
  "2a940540168e1dcbbe891ea80fac90e01f510505439c7eeffa072c773f9f6e99":
      "ns_hasbled",
  "bc08c5e6af90f441f57121ed2f30e1f4fe140ce7ada5c10b67706b32840a6a4e": "ns_hh",
  "aacf40560605d2e292397642e9c71a8b73afcb46cd34de2dd862cbe1566a940c": "ns_wfns",
  "c96fb637c60407a3ca921ce9ce42616f6586b212b0d5611e11a1b20bb343aab9":
      "ns_fisher",
  "732ad2afee7c97b7d059500e6e7a1562825065b2e4c18b387b3d18e149d72487":
      "ns_mfisher",
  "823c85116bf6e59a7389c81c7a3755dfe8dad309324a670f7d180e503f226e8f": "ns_hb",
  "5a4eb09448d6577ff7dd7c312214e04e31c629b80e61902ac4be14ae1926a1bf":
      "ns_engel",
  "efd7cfc0c638c9ae512f2627a07a5cb50b78a94bffbce3f9aff0ab68810d8c01":
      "ns_midas",
  "d7bc0f19befe417313cf8f04507bcd8459e8db78b472033357a6d172fcd8b6c8":
      "ns_mgadl",
  "a8db1f6dbbeea1de5822d8688dab1243ef711c086dbcf37f6832ba0ff84112dd": "ns_qmg",
  "b6fcc36a187852c4a495693ade565d71a8bc9cecab70bb651cbc3adb39ddd968": "ns_als",
  "e8f985afe008ba6b4611ece5d63ab0a4384e55e66b41fd1ac4957af8576ecb64":
      "ns_nihss",
  "1b3db8c709d827fcde1f7fd852a6bfe251e8419f6475595c582064ebbd97f178":
      "mds_updrs_p1",
  "4a13561fc75362bdc28dd56ddac786e747fdae1eafb779b21c0086dbb662d0fa":
      "mds_updrs_p2",
  "a705003b1e8d9c56370f424a87ad5e06cbe5058657a6c3ecba9d7a459336d5ef":
      "mds_updrs_p3",
  "d01fe06e255f543991808dedf5823e34611cdb81acd9ffb7dfc1a24108c8716a":
      "mds_updrs_p4",
  "c0b639b3640be77bb04429bdaf335bb70bf420bf89acb81b94e095e32314c020":
      "ns_engel",
  "d2814509db660713e0ad0953300c3562ad2eab84524e6b81bcea88fa41fc5bac":
      "ns_midas",
  "f02bae557a57a85c001b5f7381efb6822287c4e00b332c500cb0e1fc13af3182":
      "ns_midas",
  "d19d36c0f0804047561255b6b2a97a7c2c7c974f7a7c3e41c838393abbe52d29":
      "updrs_p1",
  "6c0d0d798e0eacefd6181838016838eb2ed73941d3cb763147113a14b65d4eda":
      "updrs_p2",
  "c20239969f52e998538402c119d95f21a4f23baa4423608be8f6775fac56adff":
      "updrs_p3",
  "4125ede73b15a219ca2062c45bf0eb017e72f155c7e59981fc17dfb103cea4f8":
      "updrs_p4",
};
const commonIds = {
  'ns_midas',
  'ns_hy',
  'ns_mas',
  'ns_mrs',
  'ns_gcs',
  'ns_four',
  'ns_abcd2',
  'ns_ich',
  'ns_aspects',
  'ns_vasc',
  'ns_hasbled',
  'ns_hh',
  'ns_wfns',
  'ns_fisher',
  'ns_mfisher',
  'ns_hb',
  'ns_engel',
};

final _profiles = Expando<(String, String?)>();
String? legacyId(Json d) {
  if (d['schema_version'] != 1) return null;
  final raw = jsonEncode(d);
  final cached = _profiles[d];
  if (cached != null && cached.$1 == raw) return cached.$2;
  final content = Map<String, dynamic>.of(d)..remove('scale_id');
  final id = _known[sha256.convert(utf8.encode(canonical(content))).toString()];
  _profiles[d] = (raw, id);
  return id;
}

bool isGuided(Json d) =>
    d['version'] == 2 &&
    const {'ns_als', 'ns_mgadl', 'ns_qmg', 'ns_nihss'}.contains(legacyId(d));
bool isCommon(Json d) =>
    isGuided(d) || d['version'] == 1 && commonIds.contains(legacyId(d));
bool isStarter(Json d) =>
    isGuided(d) ||
    d['version'] == 1 && (legacyId(d)?.startsWith('ns_') ?? false);
bool scoreSheet(Json d) =>
    isStarter(d) && !isCommon(d) && !legacyId(d)!.contains('_aps');
bool legacyDays(Json d) => legacyId(d) == 'ns_midas';
List<Json> legacyLimits(Json d) => !legacyDays(d)
    ? []
    : [
        for (final i in [1, 3])
          {
            'type': 'sum_max',
            'items': ['d$i', 'd${i + 1}'],
            'maximum': 92,
            'message': i == 1
                ? '工作或上学两项合计超过 92 天，请核对重复计日'
                : '家务两项合计超过 92 天，请核对重复计日',
          },
      ];
bool legacyMeal(Json d, Json q) =>
    isGuided(d) && legacyId(d) == 'ns_als' && q['id'] == 'meals';
List<Json> legacyGroups(Json d, Json q) => !legacyMeal(d, q)
    ? []
    : [
        for (final key in ['a', 'b'])
          {
            'id': key,
            'label': key == 'a' ? '5a · 餐具操作' : '5b · 胃造瘘操作',
            'options': [
              for (final o in choices(d, q))
                if (o['id'].startsWith(key)) o['id'],
            ],
          },
      ];
bool legacyUN(Json d, Json q) =>
    isGuided(d) &&
    legacyId(d) == 'ns_nihss' &&
    const {
      'arm_l',
      'arm_r',
      'leg_l',
      'leg_r',
      'ataxia',
      'dysarthria',
    }.contains(q['id']);
String ratingHint(Json d) {
  final warning = d['metadata']['warning'];
  if (!isStarter(d)) return warning ?? '按条目说明录入';
  if (isCommon(d)) {
    return warning == '个人练习，非正式译本。仅限虚构数据。' ? '选择符合的等级' : warning ?? '按条目说明录入';
  }
  return scoreSheet(d) ? '请按院内原表录入各项分数，不可评项请留缺失' : '2019 中国共识表 1 · 仅计算分数';
}

// 新版或副本即使只改标题也会失去旧摘要。先把隐式规则写进新定义，原表保持不变。
Json editableDefinition(Json original) {
  final Json next = jsonDecode(jsonEncode(original));
  if (!const {'ns_als', 'ns_midas', 'ns_nihss'}.contains(legacyId(original))) {
    return next;
  }
  final checks = legacyLimits(original);
  if (checks.isNotEmpty) {
    next['schema_version'] = 2;
    next['constraints'] = checks;
  }
  for (final Json q in next['items']) {
    final groups = legacyGroups(original, q);
    if (groups.isNotEmpty) {
      next['schema_version'] = 2;
      q['option_groups'] = groups;
      q['on_group_change'] = 'clear';
    }
    if (legacyUN(original, q)) {
      next['schema_version'] = 2;
      q['allowed_omissions'] = [
        for (final r in reasons)
          {
            'reason': r,
            'label': reasonText(original, q, r),
            'effect': 'missing',
          },
      ];
    }
  }
  return next;
}
