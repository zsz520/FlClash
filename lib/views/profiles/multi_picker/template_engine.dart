import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/profiles/multi_picker/picker_models.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;

const _acl4ssrConfigDir = 'assets/acl4ssr/config';
const _acl4ssrRulesDir = 'assets/acl4ssr/rules';

const _acl4ssrOnlineOrder = <String>[
  'ACL4SSR_Online.ini',
  'ACL4SSR_Online_Mini.ini',
  'ACL4SSR_Online_Mini_Ai.ini',
  'ACL4SSR_Online_Mini_Fallback.ini',
  'ACL4SSR_Online_Mini_MultiCountry.ini',
  'ACL4SSR_Online_Mini_MultiMode.ini',
  'ACL4SSR_Online_Mini_NoAuto.ini',
  'ACL4SSR_Online_Mini_AdblockPlus.ini',
  'ACL4SSR_Online_MultiCountry.ini',
  'ACL4SSR_Online_NoAuto.ini',
  'ACL4SSR_Online_NoReject.ini',
  'ACL4SSR_Online_Full.ini',
  'ACL4SSR_Online_Full_Google.ini',
  'ACL4SSR_Online_Full_MultiMode.ini',
  'ACL4SSR_Online_Full_Netflix.ini',
  'ACL4SSR_Online_Full_NoAuto.ini',
  'ACL4SSR_Online_AdblockPlus.ini',
  'ACL4SSR_Online_Full_AdblockPlus.ini',
];

const _acl4ssrLabels = <String, String>{
  'ACL4SSR_Online.ini': 'ACL4SSR Online（标准）',
  'ACL4SSR_Online_Mini.ini': 'ACL4SSR Online Mini（精简）',
  'ACL4SSR_Online_Mini_Ai.ini': 'ACL4SSR Online Mini AI',
  'ACL4SSR_Online_Mini_Fallback.ini': 'ACL4SSR Online Mini Fallback（故障转移）',
  'ACL4SSR_Online_Mini_MultiCountry.ini':
      'ACL4SSR Online Mini MultiCountry（多地区）',
  'ACL4SSR_Online_Mini_MultiMode.ini':
      'ACL4SSR Online Mini MultiMode（多模式）',
  'ACL4SSR_Online_Mini_NoAuto.ini':
      'ACL4SSR Online Mini NoAuto（无自动测速）',
  'ACL4SSR_Online_Mini_AdblockPlus.ini':
      'ACL4SSR Online Mini AdblockPlus',
  'ACL4SSR_Online_MultiCountry.ini': 'ACL4SSR Online MultiCountry（多地区）',
  'ACL4SSR_Online_NoAuto.ini': 'ACL4SSR Online NoAuto（无自动测速）',
  'ACL4SSR_Online_NoReject.ini': 'ACL4SSR Online NoReject（不去广告）',
  'ACL4SSR_Online_Full.ini': 'ACL4SSR Online Full（完整）',
  'ACL4SSR_Online_Full_Google.ini': 'ACL4SSR Online Full Google',
  'ACL4SSR_Online_Full_MultiMode.ini':
      'ACL4SSR Online Full MultiMode（多模式）',
  'ACL4SSR_Online_Full_Netflix.ini': 'ACL4SSR Online Full Netflix',
  'ACL4SSR_Online_Full_NoAuto.ini':
      'ACL4SSR Online Full NoAuto（无自动测速）',
  'ACL4SSR_Online_AdblockPlus.ini': 'ACL4SSR Online AdblockPlus（大规则）',
  'ACL4SSR_Online_Full_AdblockPlus.ini':
      'ACL4SSR Online Full AdblockPlus（大规则）',
};

const _builtinTemplates = <PickerTemplate>[
  PickerTemplate(
    id: 'common',
    name: '常用分流（推荐）',
    description:
        '内置 AI、Google、YouTube、Telegram、Netflix、Apple、Microsoft、Bilibili、国内直连、广告拦截和兜底分组，不依赖远程规则集。',
    group: 'builtin',
  ),
  PickerTemplate(
    id: 'minimal',
    name: '极简规则',
    description: '局域网和国内直连，其余流量走代理；只生成 PROXY 和 AUTO 两个组。',
    group: 'builtin',
  ),
  PickerTemplate(
    id: 'global',
    name: '全局代理',
    description: '除局域网和私有地址外全部走代理，适合排查节点或测试连通性。',
    group: 'builtin',
  ),
];

Future<List<String>> _localConfigFiles() async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final files = <String>[];
    for (final key in manifest.listAssets()) {
      if (key.startsWith('$_acl4ssrConfigDir/') && key.endsWith('.ini')) {
        final name = key.substring('$_acl4ssrConfigDir/'.length);
        if (name.isNotEmpty && !name.contains('/')) {
          files.add(name);
        }
      }
    }
    if (files.isNotEmpty) {
      return files;
    }
  } catch (_) {}
  return [..._acl4ssrOnlineOrder];
}

Future<List<PickerTemplate>> listPickerTemplates() async {
  final files = await _localConfigFiles();
  final known = [
    for (final name in _acl4ssrOnlineOrder)
      if (files.contains(name)) name,
  ];
  final others = [
    for (final name in files)
      if (!known.contains(name)) name,
  ]..sort();
  final acl4ssr = <PickerTemplate>[
    for (final file in [...known, ...others])
      PickerTemplate(
        id: 'acl4ssr:$file',
        name: _acl4ssrLabels[file] ?? file.replaceAll('.ini', ''),
        description: 'ACL4SSR 官方配置，使用内置本地规则展开。',
        group: 'acl4ssr',
      ),
  ];
  return [..._builtinTemplates, ...acl4ssr];
}

PickerTemplate pickerTemplateById(String id) {
  for (final template in _builtinTemplates) {
    if (template.id == id) {
      return template;
    }
  }
  if (id.startsWith('acl4ssr:')) {
    final file = id.substring('acl4ssr:'.length);
    return PickerTemplate(
      id: id,
      name: _acl4ssrLabels[file] ?? file.replaceAll('.ini', ''),
      description: 'ACL4SSR 官方配置，使用内置本地规则展开。',
      group: 'acl4ssr',
    );
  }
  return _builtinTemplates.first;
}

const _reservedNames = <String>{
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
  'GLOBAL',
  'PROXY',
  'AUTO',
};

const _builtinTargets = <String>{
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
};

const _inlineRuleTypes = <String>{
  'DOMAIN',
  'DOMAIN-SUFFIX',
  'DOMAIN-KEYWORD',
  'DOMAIN-REGEX',
  'DOMAIN-WILDCARD',
  'IP-CIDR',
  'IP-CIDR6',
  'IP-ASN',
  'GEOIP',
  'GEOSITE',
  'PROCESS-NAME',
  'PROCESS-PATH',
  'PROCESS-PATH-REGEX',
  'DST-PORT',
  'SRC-PORT',
  'RULE-SET',
  'URL-REGEX',
  'NETWORK',
  'AND',
  'OR',
  'NOT',
  'MATCH',
  'FINAL',
};

const _flagPairPattern = r'[\u{1F1E6}-\u{1F1FF}]{2}';

final _flagPair = RegExp(_flagPairPattern, unicode: true);

final _regionEmojis = <(RegExp, String)>[
  (RegExp(r'(香港|港|HK|Hong\s*Kong)', caseSensitive: false), '🇭🇰'),
  (RegExp(r'(台湾|台灣|台北|新北|彰化|TW|Taiwan)', caseSensitive: false), '🇹🇼'),
  (
    RegExp(
      r'(日本|东京|東京|大阪|埼玉|川日|泉日|沪日|深日|JP|Japan)',
      caseSensitive: false,
    ),
    '🇯🇵',
  ),
  (RegExp(r'(新加坡|狮城|坡|SG|Singapore)', caseSensitive: false), '🇸🇬'),
  (
    RegExp(
      r'(美国|美國|洛杉矶|硅谷|圣何塞|西雅图|纽约|芝加哥|达拉斯|波特兰|凤凰城|费利蒙|拉斯维加斯|圣克拉拉|俄勒冈|US|United States)',
      caseSensitive: false,
    ),
    '🇺🇸',
  ),
  (RegExp(r'(韩国|韓國|首尔|首爾|韩|韓|KR|Korea)', caseSensitive: false), '🇰🇷'),
  (
    RegExp(
      r'(英国|英國|伦敦|倫敦|UK|United Kingdom|Britain)',
      caseSensitive: false,
    ),
    '🇬🇧',
  ),
  (RegExp(r'(德国|德國|法兰克福|DE|Germany)', caseSensitive: false), '🇩🇪'),
  (RegExp(r'(法国|法國|巴黎|FR|France)', caseSensitive: false), '🇫🇷'),
  (RegExp(r'(加拿大|多伦多|温哥华|CA|Canada)', caseSensitive: false), '🇨🇦'),
  (RegExp(r'(澳大利亚|澳洲|悉尼|AU|Australia)', caseSensitive: false), '🇦🇺'),
  (RegExp(r'(荷兰|荷蘭|阿姆斯特丹|NL|Netherlands)', caseSensitive: false), '🇳🇱'),
  (RegExp(r'(俄罗斯|俄羅斯|莫斯科|RU|Russia)', caseSensitive: false), '🇷🇺'),
  (RegExp(r'(印度|孟买|IN|India)', caseSensitive: false), '🇮🇳'),
  (RegExp(r'(土耳其|伊斯坦布尔|TR|Turkey)', caseSensitive: false), '🇹🇷'),
  (RegExp(r'(巴西|圣保罗|BR|Brazil)', caseSensitive: false), '🇧🇷'),
  (RegExp(r'(阿根廷|AR|Argentina)', caseSensitive: false), '🇦🇷'),
  (
    RegExp(r'(马来西亚|馬來西亞|吉隆坡|MY|Malaysia)', caseSensitive: false),
    '🇲🇾',
  ),
  (RegExp(r'(泰国|泰國|曼谷|TH|Thailand)', caseSensitive: false), '🇹🇭'),
  (RegExp(r'(越南|VN|Vietnam)', caseSensitive: false), '🇻🇳'),
  (RegExp(r'(菲律宾|菲律賓|PH|Philippines)', caseSensitive: false), '🇵🇭'),
  (RegExp(r'(印度尼西亚|印尼|ID|Indonesia)', caseSensitive: false), '🇮🇩'),
  (RegExp(r'(澳门|澳門|MO|Macau)', caseSensitive: false), '🇲🇴'),
  (RegExp(r'(瑞士|CH|Switzerland)', caseSensitive: false), '🇨🇭'),
  (RegExp(r'(瑞典|SE|Sweden)', caseSensitive: false), '🇸🇪'),
  (RegExp(r'(意大利|IT|Italy)', caseSensitive: false), '🇮🇹'),
  (RegExp(r'(西班牙|ES|Spain)', caseSensitive: false), '🇪🇸'),
  (RegExp(r'(阿联酋|迪拜|AE|UAE)', caseSensitive: false), '🇦🇪'),
  (RegExp(r'(以色列|IL|Israel)', caseSensitive: false), '🇮🇱'),
  (RegExp(r'(中国|中國|回国|回國|CN|China)', caseSensitive: false), '🇨🇳'),
];

int? _toPort(Object? value) {
  final port = int.tryParse('${value ?? ''}'.trim());
  if (port == null || port <= 0 || port >= 65536) {
    return null;
  }
  return port;
}

String _addRegionEmoji(String name) {
  final value = name.trim();
  if (value.isEmpty || _flagPair.hasMatch(value)) {
    return value;
  }
  for (final (pattern, flag) in _regionEmojis) {
    if (pattern.hasMatch(value)) {
      return '$flag $value';
    }
  }
  return value;
}

String _uniqueName(String baseName, String source, Set<String> usedNames) {
  if (usedNames.add(baseName)) {
    return baseName;
  }
  final suffix = source.isEmpty ? '' : ' · $source';
  var candidate = '$baseName$suffix';
  var counter = 2;
  while (!usedNames.add(candidate)) {
    candidate = '$baseName$suffix ($counter)';
    counter += 1;
  }
  return candidate;
}

Set<String> _builtinGroupNames(String templateId) {
  final template = _builtinTemplate(templateId, const []);
  return {
    for (final group in template['proxy-groups'] as List<dynamic>)
      (group as Map<String, dynamic>)['name'] as String,
  };
}

Map<String, dynamic> _builtinTemplate(String templateId, List<String> nodeNames) {
  if (templateId == 'common') {
    return {
      'proxy-groups': _commonGroups(nodeNames),
      'rules': _commonRules(),
    };
  }
  if (templateId == 'minimal') {
    return {
      'proxy-groups': _minimalGroups(nodeNames),
      'rules': [..._privateRules(), 'GEOIP,CN,DIRECT', 'MATCH,PROXY'],
    };
  }
  if (templateId == 'global') {
    return {
      'proxy-groups': _minimalGroups(nodeNames),
      'rules': [..._privateRules(), 'MATCH,PROXY'],
    };
  }
  throw MessageException('未知的分流模板：$templateId');
}

Map<String, dynamic> _urlTestGroup(String name, List<String> nodeNames) => {
  'name': name,
  'type': 'url-test',
  'proxies': [...nodeNames],
  'url': 'http://www.gstatic.com/generate_204',
  'interval': 300,
  'tolerance': 50,
};

List<Map<String, dynamic>> _minimalGroups(List<String> nodeNames) => [
  {
    'name': 'PROXY',
    'type': 'select',
    'proxies': ['AUTO', ...nodeNames, 'DIRECT'],
  },
  _urlTestGroup('AUTO', nodeNames),
];

List<Map<String, dynamic>> _commonGroups(List<String> nodeNames) {
  const main = '🚀 节点选择';
  const auto = '♻️ 自动选择';
  const foreign = '🔰 国外流量';
  const direct = '🎯 全球直连';
  final foreignOptions = [foreign, main, auto, 'DIRECT'];
  return [
    {
      'name': main,
      'type': 'select',
      'proxies': [auto, ...nodeNames, 'DIRECT'],
    },
    _urlTestGroup(auto, nodeNames),
    {
      'name': foreign,
      'type': 'select',
      'proxies': [main, auto, 'DIRECT'],
    },
    {'name': '📹 YouTube', 'type': 'select', 'proxies': foreignOptions},
    {'name': '🎥 Netflix', 'type': 'select', 'proxies': foreignOptions},
    {'name': '🤖 AI 服务', 'type': 'select', 'proxies': foreignOptions},
    {'name': '🔍 Google', 'type': 'select', 'proxies': foreignOptions},
    {'name': '📲 Telegram', 'type': 'select', 'proxies': foreignOptions},
    {
      'name': '🍎 Apple',
      'type': 'select',
      'proxies': ['DIRECT', main, auto],
    },
    {
      'name': 'Ⓜ️ Microsoft',
      'type': 'select',
      'proxies': ['DIRECT', main, auto],
    },
    {
      'name': '📺 Bilibili',
      'type': 'select',
      'proxies': ['DIRECT', main, auto],
    },
    {
      'name': direct,
      'type': 'select',
      'proxies': ['DIRECT', main],
    },
    {
      'name': '🛑 广告拦截',
      'type': 'select',
      'proxies': ['REJECT', 'DIRECT'],
    },
    {
      'name': '🐟 漏网之鱼',
      'type': 'select',
      'proxies': [main, foreign, 'DIRECT'],
    },
  ];
}

List<String> _domainRules(List<String> domains, String target) => [
  for (final domain in domains) 'DOMAIN-SUFFIX,$domain,$target',
];

List<String> _privateRules() => const [
  'DOMAIN-SUFFIX,local,DIRECT',
  'DOMAIN-SUFFIX,lan,DIRECT',
  'DOMAIN,localhost,DIRECT',
  'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
  'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
  'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
  'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
  'IP-CIDR,100.64.0.0/10,DIRECT,no-resolve',
  'IP-CIDR,169.254.0.0/16,DIRECT,no-resolve',
];

List<String> _commonRules() {
  const ads = '🛑 广告拦截';
  const direct = '🎯 全球直连';
  const ai = '🤖 AI 服务';
  const youtube = '📹 YouTube';
  const google = '🔍 Google';
  const telegram = '📲 Telegram';
  const netflix = '🎥 Netflix';
  const bilibili = '📺 Bilibili';
  const apple = '🍎 Apple';
  const microsoft = 'Ⓜ️ Microsoft';
  return [
    ..._domainRules(_adsDomains, ads),
    ..._privateRules(),
    ..._domainRules(_aiDomains, ai),
    ..._domainRules(_youtubeDomains, youtube),
    'DOMAIN-KEYWORD,youtube,$youtube',
    ..._domainRules(_googleDomains, google),
    ..._domainRules(_telegramDomains, telegram),
    for (final cidr in _telegramCidrs) 'IP-CIDR,$cidr,$telegram,no-resolve',
    ..._domainRules(_netflixDomains, netflix),
    ..._domainRules(_bilibiliDomains, bilibili),
    ..._domainRules(_appleDomains, apple),
    ..._domainRules(_microsoftDomains, microsoft),
    ..._domainRules(_cnDirectDomains, direct),
    'DOMAIN-SUFFIX,cn,$direct',
    'GEOIP,CN,$direct',
    'MATCH,🐟 漏网之鱼',
  ];
}

const _adsDomains = <String>[
  'doubleclick.net',
  'googlesyndication.com',
  'googleadservices.com',
  'google-analytics.com',
  'googletagmanager.com',
  'adservice.google.com',
  'ads.youtube.com',
  'app-measurement.com',
  'appsflyer.com',
  'adjust.com',
  'unityads.unity3d.com',
  'adcolony.com',
  'vungle.com',
  'chartboost.com',
  'scorecardresearch.com',
  'mopub.com',
  'inmobi.com',
  'applovin.com',
];

const _aiDomains = <String>[
  'openai.com',
  'chatgpt.com',
  'oaistatic.com',
  'oaiusercontent.com',
  'anthropic.com',
  'claude.ai',
  'claude.com',
  'gemini.google.com',
  'aistudio.google.com',
  'generativelanguage.googleapis.com',
  'perplexity.ai',
  'poe.com',
  'midjourney.com',
  'copilot.microsoft.com',
  'cursor.com',
  'cursor.sh',
  'groq.com',
  'mistral.ai',
  'x.ai',
  'grok.com',
];

const _youtubeDomains = <String>[
  'youtube.com',
  'youtu.be',
  'youtube-nocookie.com',
  'googlevideo.com',
  'ytimg.com',
  'youtubei.googleapis.com',
  'yt3.ggpht.com',
];

const _googleDomains = <String>[
  'google.com',
  'google.com.hk',
  'google.com.tw',
  'google.co.jp',
  'googleapis.com',
  'gstatic.com',
  'googleusercontent.com',
  'gmail.com',
  'ggpht.com',
  'withgoogle.com',
];

const _telegramDomains = <String>[
  'telegram.org',
  't.me',
  'telegram.me',
  'telegra.ph',
  'tdesktop.com',
  'telegram-cdn.org',
];

const _telegramCidrs = <String>[
  '91.105.192.0/23',
  '91.108.4.0/22',
  '91.108.8.0/22',
  '91.108.12.0/22',
  '91.108.16.0/22',
  '91.108.20.0/22',
  '91.108.56.0/22',
  '149.154.160.0/20',
  '185.76.151.0/24',
];

const _netflixDomains = <String>[
  'netflix.com',
  'netflix.net',
  'nflxvideo.net',
  'nflximg.net',
  'nflxext.com',
  'nflxso.net',
  'fast.com',
];

const _bilibiliDomains = <String>[
  'bilibili.com',
  'biliapi.com',
  'biliapi.net',
  'bilivideo.com',
  'bilivideo.cn',
  'hdslb.com',
  'b23.tv',
];

const _appleDomains = <String>[
  'apple.com',
  'icloud.com',
  'mzstatic.com',
  'cdn-apple.com',
  'aaplimg.com',
  'itunes.com',
  'appstore.com',
  'apple-dns.net',
];

const _microsoftDomains = <String>[
  'microsoft.com',
  'windowsupdate.com',
  'windows.net',
  'office.com',
  'office365.com',
  'live.com',
  'msn.com',
  'bing.com',
  'xbox.com',
  'msftconnecttest.com',
  'msftncsi.com',
  'visualstudio.com',
  'azure.com',
];

const _cnDirectDomains = <String>[
  'baidu.com',
  'qq.com',
  'weixin.qq.com',
  'wechat.com',
  'taobao.com',
  'tmall.com',
  'jd.com',
  'weibo.com',
  'zhihu.com',
  'douyin.com',
  'douyinpic.com',
  'bytedance.com',
  'toutiao.com',
  '163.com',
  '126.com',
  'alipay.com',
  'aliyun.com',
  'aliyuncs.com',
  'meituan.com',
  'dianping.com',
  'pinduoduo.com',
  'xiaohongshu.com',
  'xhscdn.com',
  'ctrip.com',
  'tencent.com',
  'qcloud.com',
  'myqcloud.com',
  'huawei.com',
  'xiaomi.com',
  'mi.com',
  'oppo.com',
  'vivo.com',
  'amap.com',
  'autonavi.com',
  'csdn.net',
  'gitee.com',
  'jianshu.com',
  'douban.com',
  'iqiyi.com',
  'youku.com',
  'mgtv.com',
  'kuaishou.com',
  'kuaishoucdn.com',
  'qpic.cn',
  'gtimg.com',
  'byteimg.com',
  'pstatp.com',
  'snssdk.com',
  'ixigua.com',
  'feishu.cn',
  'dingtalk.com',
  'wps.cn',
];

Map<String, dynamic> _dohDnsConfig() => {
  'enable': true,
  'ipv6': false,
  'enhanced-mode': 'fake-ip',
  'fake-ip-range': '198.18.0.1/16',
  'nameserver': [
    'https://dns.alidns.com/dns-query',
    'https://doh.pub/dns-query',
  ],
  'fallback': [
    'https://dns.google/dns-query',
    'https://cloudflare-dns.com/dns-query',
  ],
  'fallback-filter': {'geoip': true, 'geoip-code': 'CN'},
};

class _IniRuleset {
  final String group;
  final String spec;

  const _IniRuleset(this.group, this.spec);
}

class _IniGroupSpec {
  final String name;
  final String type;
  final List<String> args;

  const _IniGroupSpec(this.name, this.type, this.args);
}

class _ParsedIni {
  final List<_IniRuleset> rulesets;
  final List<_IniGroupSpec> groups;

  const _ParsedIni(this.rulesets, this.groups);
}

_ParsedIni _parseIni(String text) {
  final rulesets = <_IniRuleset>[];
  final groups = <_IniGroupSpec>[];
  final rulesetPattern = RegExp(
    r'^ruleset\s*=\s*(.+)$',
    caseSensitive: false,
  );
  final groupPattern = RegExp(
    r'^custom_proxy_group\s*=\s*(.+)$',
    caseSensitive: false,
  );
  final source = text.replaceFirst(RegExp(r'^\uFEFF'), '');
  for (final rawLine in source.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty ||
        line.startsWith(';') ||
        line.startsWith('#') ||
        line.startsWith('[')) {
      continue;
    }
    final rulesetMatch = rulesetPattern.firstMatch(line);
    if (rulesetMatch != null) {
      final value = rulesetMatch.group(1)!.trim();
      final comma = value.indexOf(',');
      if (comma < 0) {
        continue;
      }
      final group = value.substring(0, comma).trim();
      final spec = value.substring(comma + 1).trim();
      if (group.isNotEmpty && spec.isNotEmpty) {
        rulesets.add(_IniRuleset(group, spec));
      }
      continue;
    }
    final groupMatch = groupPattern.firstMatch(line);
    if (groupMatch != null) {
      final parts = groupMatch
          .group(1)!
          .trim()
          .split('`')
          .map((part) => part.trim())
          .toList();
      if (parts.length < 2) {
        continue;
      }
      final name = parts[0];
      final type = parts[1].toLowerCase();
      if (name.isNotEmpty && type.isNotEmpty) {
        groups.add(_IniGroupSpec(name, type, parts.sublist(2)));
      }
    }
  }
  return _ParsedIni(rulesets, groups);
}

List<String> _collectGroupNames(_ParsedIni parsed) {
  final names = <String>[];
  final seen = <String>{};
  for (final group in parsed.groups) {
    final name = group.name.trim();
    if (name.isNotEmpty && seen.add(name)) {
      names.add(name);
    }
  }
  for (final ruleset in parsed.rulesets) {
    final group = ruleset.group.trim();
    if (group.isNotEmpty &&
        !_builtinTargets.contains(group) &&
        seen.add(group)) {
      names.add(group);
    }
  }
  return names;
}

Future<String> _loadIni(String filename) async {
  if (!filename.endsWith('.ini') ||
      filename.contains('/') ||
      filename.contains('\\') ||
      filename.contains('..')) {
    throw const MessageException('无效的 ACL4SSR 配置名称');
  }
  try {
    return await rootBundle.loadString('$_acl4ssrConfigDir/$filename');
  } catch (_) {
    throw MessageException('未找到 ACL4SSR 配置：$filename');
  }
}

class _RulesetSpec {
  final bool inline;
  final String rule;
  final String source;
  final String ruleType;

  const _RulesetSpec({
    this.inline = false,
    this.rule = '',
    this.source = '',
    this.ruleType = 'classical',
  });
}

_RulesetSpec _parseRulesetSpec(String spec) {
  final value = spec.trim();
  if (value.startsWith('[]')) {
    return _RulesetSpec(inline: true, rule: value.substring(2).trim());
  }
  var ruleType = 'classical';
  var source = value;
  final typeMatch = RegExp(
    r'^(surge|quanx|clash-domain|clash-ipcidr|clash-classic):(.+)$',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(value);
  if (typeMatch != null) {
    final prefix = typeMatch.group(1)!.toLowerCase();
    source = typeMatch.group(2)!.trim();
    if (prefix == 'clash-domain') {
      ruleType = 'domain';
    } else if (prefix == 'clash-ipcidr') {
      ruleType = 'ipcidr';
    }
  }
  final comma = source.lastIndexOf(',');
  if (comma >= 0) {
    final tail = source.substring(comma + 1).trim();
    if (int.tryParse(tail) != null) {
      source = source.substring(0, comma).trim();
    }
  }
  return _RulesetSpec(source: source, ruleType: ruleType);
}

List<String> _localRuleCandidates(String source) {
  final normalized = source.replaceAll('\\', '/').trim();
  final isHttp = RegExp(
    r'^https?://',
    caseSensitive: false,
  ).hasMatch(normalized);
  final path = isHttp ? (Uri.tryParse(normalized)?.path ?? normalized) : normalized;
  final candidates = <String>[];
  void addFrom(String prefix) {
    if (!path.startsWith(prefix)) {
      return;
    }
    final relative = path.substring(prefix.length);
    if (relative.isNotEmpty && !candidates.contains(relative)) {
      candidates.add(relative);
    }
  }

  final clashIndex = path.indexOf('/Clash/');
  if (clashIndex >= 0) {
    final relative = path.substring(clashIndex + '/Clash/'.length);
    if (relative.isNotEmpty && !candidates.contains(relative)) {
      candidates.add(relative);
    }
  }
  addFrom('Clash/');
  addFrom('rules/');
  final aclIndex = path.indexOf('ACL4SSR/Clash/');
  if (aclIndex >= 0) {
    final relative = path.substring(aclIndex + 'ACL4SSR/Clash/'.length);
    if (relative.isNotEmpty && !candidates.contains(relative)) {
      candidates.add(relative);
    }
  }
  final trimmed = path.replaceFirst(RegExp(r'^/+'), '');
  if (trimmed.isNotEmpty && !candidates.contains(trimmed)) {
    candidates.add(trimmed);
  }
  return candidates
      .where(
        (relative) =>
            relative.isNotEmpty && !relative.split('/').contains('..'),
      )
      .toList();
}

Future<String> _readRulesetText(String source) async {
  for (final relative in _localRuleCandidates(source)) {
    try {
      return await rootBundle.loadString('$_acl4ssrRulesDir/$relative');
    } catch (_) {
      continue;
    }
  }
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(source)) {
    final response = await request.getFileResponseForUrl(source);
    final data = response.data ?? Uint8List(0);
    return utf8.decode(decompressUnlabeled(data), allowMalformed: true);
  }
  throw MessageException('未找到本地规则文件：$source');
}

List<String> _parseRulesetPayload(String text) {
  if (text.trimLeft().startsWith('payload:')) {
    try {
      final data = loadPlainYaml(text);
      if (data is Map && data['payload'] is List) {
        final payload = <String>[];
        for (final item in data['payload'] as List) {
          final value = '$item'.trim();
          if (value.isNotEmpty) {
            payload.add(value);
          }
        }
        return payload;
      }
    } catch (_) {}
  }
  final lines = <String>[];
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.split('#').first.trim();
    if (line.isNotEmpty) {
      lines.add(line);
    }
  }
  return lines;
}

Future<List<String>> _rulesetPayload(
  String source,
  Map<String, List<String>> cache,
) async {
  final cached = cache[source];
  if (cached != null) {
    return cached;
  }
  final payload = _parseRulesetPayload(await _readRulesetText(source));
  cache[source] = payload;
  return payload;
}

String _sanitizeRegex(String pattern) {
  const classEscapes = {'w', 'W', 'd', 'D', 's', 'S'};
  bool isClassEscapeAt(int index) {
    if (index < 0 || index + 1 >= pattern.length) {
      return false;
    }
    if (pattern[index] != '\\') {
      return false;
    }
    if (!classEscapes.contains(pattern[index + 1])) {
      return false;
    }
    var slashes = 0;
    var cursor = index - 1;
    while (cursor >= 0 && pattern[cursor] == '\\') {
      slashes += 1;
      cursor -= 1;
    }
    return slashes.isEven;
  }

  final out = StringBuffer();
  var inClass = false;
  var index = 0;
  while (index < pattern.length) {
    final char = pattern[index];
    if (char == '\\' && index + 1 < pattern.length) {
      out
        ..write(char)
        ..write(pattern[index + 1]);
      index += 2;
      continue;
    }
    if (char == '[' && !inClass) {
      inClass = true;
      out.write(char);
      index += 1;
      continue;
    }
    if (char == ']' && inClass) {
      inClass = false;
      out.write(char);
      index += 1;
      continue;
    }
    if (inClass &&
        char == '-' &&
        (isClassEscapeAt(index - 2) || isClassEscapeAt(index + 1))) {
      out.write(r'\-');
      index += 1;
      continue;
    }
    out.write(char);
    index += 1;
  }
  return out.toString();
}

bool _isRegexRuleType(String type) {
  final upper = type.toUpperCase();
  return upper == 'URL-REGEX' ||
      upper == 'DOMAIN-REGEX' ||
      upper == 'PROCESS-PATH-REGEX' ||
      upper == 'PROCESS-NAME-REGEX';
}

List<String> _inlineRulesFromSpec(String ruleText, String group) {
  final rule = ruleText.trim();
  if (rule.isEmpty) {
    return const [];
  }
  final upper = rule.toUpperCase();
  if (upper == 'FINAL' || upper == 'MATCH' || upper.startsWith('MATCH,')) {
    return ['MATCH,$group'];
  }
  final parts = rule.split(',').map((part) => part.trim()).toList();
  if (parts.length >= 2 && _inlineRuleTypes.contains(parts[0].toUpperCase())) {
    final value = _isRegexRuleType(parts[0])
        ? _sanitizeRegex(parts[1])
        : parts[1];
    return [[parts[0], value, group, ...parts.sublist(2)].join(',')];
  }
  return ['$rule,$group'];
}

List<String> _rulesFromPayload(
  List<String> payload,
  String ruleType,
  String group,
) {
  final rules = <String>[];
  if (ruleType == 'domain') {
    for (final line in payload) {
      var domain = line.trim();
      if (domain.isEmpty || domain.startsWith(';') || domain.startsWith('#')) {
        continue;
      }
      if (domain.startsWith('+.') || domain.startsWith('.')) {
        domain = domain.startsWith('+.')
            ? domain.substring(2)
            : domain.substring(1);
        if (domain.isNotEmpty) {
          rules.add('DOMAIN-SUFFIX,$domain,$group');
        }
      } else if (domain.startsWith('*')) {
        continue;
      } else {
        rules.add('DOMAIN,$domain,$group');
      }
    }
    return rules;
  }
  if (ruleType == 'ipcidr') {
    for (final line in payload) {
      final cidr = line.trim();
      if (cidr.isEmpty || cidr.startsWith(';') || cidr.startsWith('#')) {
        continue;
      }
      final ruleName = cidr.contains(':') ? 'IP-CIDR6' : 'IP-CIDR';
      rules.add('$ruleName,$cidr,$group,no-resolve');
    }
    return rules;
  }
  for (final line in payload) {
    final rule = line.trim();
    if (rule.isEmpty || rule.startsWith(';') || rule.startsWith('#')) {
      continue;
    }
    final parts = rule.split(',').map((part) => part.trim()).toList();
    if (parts.length < 2) {
      continue;
    }
    if (_isRegexRuleType(parts[0])) {
      rules.add([
        parts[0],
        _sanitizeRegex(parts[1]),
        group,
        ...parts.sublist(2),
      ].join(','));
    } else if (parts.length >= 3 && parts[2].toLowerCase() == 'no-resolve') {
      rules.add('${parts[0]},${parts[1]},$group,no-resolve');
    } else {
      rules.add('$rule,$group');
    }
  }
  return rules;
}

List<String> _dedupe(List<String> items) {
  final seen = <String>{};
  return [
    for (final item in items)
      if (seen.add(item)) item,
  ];
}

List<String> _matchNodes(String pattern, List<String> nodeNames) {
  if (pattern == '.*' || pattern == '*') {
    return [...nodeNames];
  }
  RegExp? compiled;
  try {
    compiled = RegExp(pattern, caseSensitive: false);
  } catch (_) {
    try {
      compiled = RegExp(pattern);
    } catch (_) {
      compiled = null;
    }
  }
  if (compiled == null) {
    return const [];
  }
  return [
    for (final name in nodeNames)
      if (compiled.hasMatch(name)) name,
  ];
}

List<int?> _parseTiming(String value) {
  if (value.isEmpty) {
    return const [];
  }
  return [
    for (final part in value.split(',')) int.tryParse(part.trim()),
  ];
}

List<Map<String, dynamic>> _buildProxyGroups(
  List<_IniGroupSpec> specs,
  List<String> nodeNames,
) {
  final rawGroups = <Map<String, dynamic>>[];
  final droppedNames = <String>{};
  for (final spec in specs) {
    final name = spec.name.trim();
    final groupType = spec.type.isEmpty ? 'select' : spec.type.toLowerCase();
    if (name.isEmpty) {
      continue;
    }
    if (groupType == 'select') {
      final proxies = <String>[];
      for (final rawArg in spec.args) {
        final arg = rawArg.trim();
        if (arg.isEmpty) {
          continue;
        }
        if (arg.startsWith('[]')) {
          final literal = arg.substring(2).trim();
          if (literal.isNotEmpty) {
            proxies.add(literal);
          }
        } else if (arg == '.*' || arg == '*') {
          proxies.addAll(nodeNames);
        } else {
          proxies.addAll(_matchNodes(arg, nodeNames));
        }
      }
      final deduped = _dedupe(proxies);
      if (deduped.isEmpty) {
        droppedNames.add(name);
        continue;
      }
      rawGroups.add({
        'name': name,
        'type': 'select',
        'proxies': deduped,
      });
      continue;
    }
    if (groupType == 'url-test' ||
        groupType == 'fallback' ||
        groupType == 'load-balance') {
      final pattern = spec.args.isNotEmpty ? spec.args[0].trim() : '.*';
      final proxies = _dedupe(_matchNodes(pattern, nodeNames));
      if (proxies.isEmpty) {
        droppedNames.add(name);
        continue;
      }
      final url = spec.args.length > 1 && spec.args[1].trim().isNotEmpty
          ? spec.args[1].trim()
          : 'http://www.gstatic.com/generate_204';
      final timing = _parseTiming(
        spec.args.length > 2 ? spec.args[2].trim() : '',
      );
      final first = timing.isNotEmpty ? timing[0] : null;
      final interval = first != null && first != 0
          ? first
          : (groupType == 'url-test' ? 300 : 180);
      final tolerance = timing.length > 2 ? timing[2] : null;
      final group = <String, dynamic>{
        'name': name,
        'type': groupType,
        'proxies': proxies,
        'url': url,
        'interval': interval,
      };
      if (groupType == 'url-test' && tolerance != null) {
        group['tolerance'] = tolerance;
      }
      if (groupType == 'load-balance') {
        group['strategy'] = 'consistent-hashing';
      }
      rawGroups.add(group);
    }
  }

  for (final group in rawGroups) {
    if (group['type'] == 'select') {
      group['proxies'] = _dedupe([
        for (final item in group['proxies'] as List<String>)
          if (!droppedNames.contains(item)) item,
      ]);
    }
  }
  final finalGroups = [
    for (final group in rawGroups)
      if ((group['proxies'] as List).isNotEmpty) group,
  ];
  if (finalGroups.isEmpty) {
    return [
      {
        'name': 'PROXY',
        'type': 'select',
        'proxies': [...nodeNames, 'DIRECT'],
      },
      {
        'name': 'AUTO',
        'type': 'url-test',
        'proxies': [...nodeNames],
        'url': 'http://www.gstatic.com/generate_204',
        'interval': 300,
        'tolerance': 50,
      },
    ];
  }
  return finalGroups;
}

List<String> _collectRuleTargets(List<String> rules) {
  final targets = <String>[];
  final seen = <String>{};
  for (final rule in rules) {
    final parts = rule.split(',').map((part) => part.trim()).toList();
    if (parts.isEmpty) {
      continue;
    }
    final type = parts[0].toUpperCase();
    String target = '';
    if (type == 'MATCH' || type == 'FINAL') {
      target = parts.length >= 2 ? parts[1] : '';
    } else if (parts.length >= 3) {
      target = parts[2];
    }
    if (target.isNotEmpty && seen.add(target)) {
      targets.add(target);
    }
  }
  return targets;
}

Future<Map<String, dynamic>> _buildAclTemplate(
  String iniText,
  List<String> proxyNames,
) async {
  final parsed = _parseIni(iniText);
  final groups = _buildProxyGroups(parsed.groups, proxyNames);
  final rules = <String>[];
  final cache = <String, List<String>>{};
  for (final ruleset in parsed.rulesets) {
    final spec = _parseRulesetSpec(ruleset.spec);
    if (spec.inline) {
      rules.addAll(_inlineRulesFromSpec(spec.rule, ruleset.group));
      continue;
    }
    final payload = await _rulesetPayload(spec.source, cache);
    rules.addAll(_rulesFromPayload(payload, spec.ruleType, ruleset.group));
  }
  final deduped = _dedupe(rules);
  final existingNames = {
    for (final group in groups) group['name'] as String,
  };
  final mainName = groups.isNotEmpty ? groups.first['name'] as String : 'PROXY';
  for (final target in _collectRuleTargets(deduped)) {
    if (existingNames.contains(target) || _builtinTargets.contains(target)) {
      continue;
    }
    groups.add({
      'name': target,
      'type': 'select',
      'proxies': [mainName, 'DIRECT'],
    });
    existingNames.add(target);
  }
  return {'proxy-groups': groups, 'rules': deduped};
}

({
  List<Map<String, dynamic>> proxies,
  Map<String, String> renamed,
}) _buildProxies(
  List<PickerNode> nodes,
  PickerOptions options,
  Set<String> usedNames, {
  Map<String, String> sourceRemarks = const {},
  bool appendSourceRemark = false,
}) {
  final proxies = <Map<String, dynamic>>[];
  final renamed = <String, String>{};
  for (final node in nodes) {
    final raw = node.proxy;
    final type = '${raw['type'] ?? ''}'.trim();
    final server = '${raw['server'] ?? ''}'.trim();
    if (type.isEmpty || server.isEmpty) {
      throw MessageException('节点数据不完整：${node.name}');
    }
    final port = _toPort(raw['port']);
    if (port == null) {
      throw MessageException('节点 ${node.name} 的端口无效');
    }
    final originalName = node.name.trim();
    var baseName = originalName;
    if (baseName.isEmpty) {
      baseName = '${type.toUpperCase()} $server:$port';
    }
    if (options.emoji) {
      baseName = _addRegionEmoji(baseName);
    }
    if (appendSourceRemark) {
      final remark = sourceRemarks[node.sourceLabel]?.trim() ?? '';
      if (remark.isNotEmpty) {
        baseName = '$baseName [$remark]';
      }
    }
    final name = _uniqueName(baseName, node.sourceLabel, usedNames);
    renamed['${node.sourceLabel}\u0000$originalName'] = name;
    final proxy = Map<String, dynamic>.from(raw);
    proxy['name'] = name;
    proxy['port'] = port;
    proxies.add(proxy);
  }
  _applyProxyOptions(proxies, options);
  return (proxies: proxies, renamed: renamed);
}

void _applyProxyOptions(
  List<Map<String, dynamic>> proxies,
  PickerOptions options,
) {
  const tlsOnlyTypes = {'trojan', 'hysteria', 'hysteria2', 'tuic', 'anytls'};
  const udpTypes = {
    'ss',
    'ssr',
    'vmess',
    'vless',
    'trojan',
    'hysteria',
    'hysteria2',
    'tuic',
    'socks5',
    'anytls',
  };
  for (final proxy in proxies) {
    final type = '${proxy['type'] ?? ''}'.toLowerCase();
    if (options.udp && udpTypes.contains(type)) {
      proxy['udp'] = true;
    }
    if (options.scv) {
      final tls =
          tlsOnlyTypes.contains(type) ||
          ((type == 'vmess' || type == 'vless') && proxy['tls'] == true);
      if (tls) {
        proxy['skip-cert-verify'] = true;
      }
    }
  }
  if (options.sort) {
    proxies.sort(
      (a, b) => '${a['name'] ?? ''}'
          .toLowerCase()
          .compareTo('${b['name'] ?? ''}'.toLowerCase()),
    );
  }
}

Object? _deepCopy(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        '${entry.key}': _deepCopy(entry.value),
    };
  }
  if (value is List) {
    return [for (final item in value) _deepCopy(item)];
  }
  return value;
}

Set<String> _subscriptionGroupNames(Map<String, dynamic> config) {
  final groups = config['proxy-groups'];
  if (groups is! List) {
    return const {};
  }
  return {
    for (final group in groups)
      if (group is Map && '${group['name'] ?? ''}'.trim().isNotEmpty)
        '${group['name']}'.trim(),
  };
}

Map<String, dynamic> _buildSubscriptionConfig(
  Map<String, dynamic> template,
  SubscriptionTemplate subscription,
  List<Map<String, dynamic>> proxies,
  Map<String, String> renamed,
) {
  final config = _deepCopy(template) as Map<String, dynamic>;
  final selectedNames = [for (final proxy in proxies) proxy['name'] as String];
  final source = subscription.sourceLabel;
  final originalNames = subscription.nodeNames;
  config.remove('proxy-providers');
  config['proxies'] = proxies;
  final rawGroups = config['proxy-groups'];
  final groups = <Map<String, dynamic>>[];
  if (rawGroups is List) {
    for (final raw in rawGroups) {
      if (raw is! Map) {
        continue;
      }
      final group = _deepCopy(raw) as Map<String, dynamic>;
      final mapped = <String>[];
      final seen = <String>{};
      void add(String name) {
        if (name.isNotEmpty && seen.add(name)) {
          mapped.add(name);
        }
      }

      var carriesNodes = false;
      final rawProxies = group['proxies'];
      if (rawProxies is List) {
        for (final item in rawProxies) {
          final entry = '$item';
          final renamedName = renamed['$source\u0000$entry'];
          if (renamedName != null) {
            carriesNodes = true;
            add(renamedName);
          } else if (originalNames.contains(entry)) {
            carriesNodes = true;
          } else {
            add(entry);
          }
        }
      }
      if (group.containsKey('use') ||
          group['include-all'] == true ||
          group['include-all-proxies'] == true ||
          group['include-all-providers'] == true) {
        group
          ..remove('use')
          ..remove('include-all')
          ..remove('include-all-proxies')
          ..remove('include-all-providers');
        carriesNodes = true;
      }
      if (carriesNodes) {
        for (final name in selectedNames) {
          add(name);
        }
      }
      if (mapped.isEmpty) {
        for (final name in selectedNames) {
          add(name);
        }
        if (mapped.isEmpty) {
          add('DIRECT');
        }
      }
      group['proxies'] = mapped;
      groups.add(group);
    }
  }
  if (groups.isEmpty) {
    final fallback = _builtinTemplate('minimal', selectedNames);
    config['proxy-groups'] = fallback['proxy-groups'];
  } else {
    config['proxy-groups'] = groups;
  }
  final rules = config['rules'];
  if (rules is! List || rules.isEmpty) {
    final fallback = _builtinTemplate('minimal', selectedNames);
    config['rules'] = fallback['rules'];
  }
  return config;
}

Future<String> generatePickerConfig(
  List<PickerNode> nodes, {
  required String templateId,
  PickerOptions options = const PickerOptions(),
  SubscriptionTemplate? subscriptionTemplate,
  Map<String, String> sourceRemarks = const {},
  bool appendSourceRemark = false,
}) async {
  if (nodes.isEmpty) {
    throw const MessageException('请至少选择一个节点');
  }
  final isSubscription = templateId.startsWith('sub:');
  final Map<String, dynamic>? subscriptionConfig = isSubscription
      ? subscriptionTemplate?.config
      : null;
  if (isSubscription &&
      (subscriptionTemplate == null || subscriptionConfig == null)) {
    throw const MessageException('订阅自带模板不可用，请重新拉取订阅');
  }
  String? iniText;
  Set<String> templateGroupNames;
  if (isSubscription) {
    templateGroupNames = _subscriptionGroupNames(subscriptionConfig!);
  } else if (templateId.startsWith('acl4ssr:')) {
    final filename = templateId.substring('acl4ssr:'.length);
    iniText = await _loadIni(filename);
    templateGroupNames = _collectGroupNames(_parseIni(iniText)).toSet();
  } else {
    templateGroupNames = _builtinGroupNames(templateId);
  }
  final usedNames = <String>{..._reservedNames, ...templateGroupNames};
  final built = _buildProxies(
    nodes,
    options,
    usedNames,
    sourceRemarks: sourceRemarks,
    appendSourceRemark: appendSourceRemark,
  );
  final proxies = built.proxies;
  final proxyNames = [for (final proxy in proxies) proxy['name'] as String];
  final Map<String, dynamic> config;
  if (options.nodeList) {
    config = {'proxies': proxies};
  } else if (isSubscription) {
    config = _buildSubscriptionConfig(
      subscriptionConfig!,
      subscriptionTemplate!,
      proxies,
      built.renamed,
    );
  } else {
    final Map<String, dynamic> parts;
    if (iniText != null) {
      parts = await _buildAclTemplate(iniText, proxyNames);
    } else {
      parts = _builtinTemplate(templateId, proxyNames);
    }
    config = {
      'mixed-port': 7890,
      'allow-lan': false,
      'bind-address': '127.0.0.1',
      'mode': 'rule',
      'log-level': 'info',
      'ipv6': false,
      'unified-delay': true,
      'proxies': proxies,
      'proxy-groups': parts['proxy-groups'],
      'rules': parts['rules'],
    };
  }
  if (options.doh && !config.containsKey('dns')) {
    config['dns'] = _dohDnsConfig();
  }
  final body = await encodeYamlTask(config);
  return '# Generated by FlClash multi-subscription picker\n'
      '# Nodes: ${proxies.length}\n$body';
}
