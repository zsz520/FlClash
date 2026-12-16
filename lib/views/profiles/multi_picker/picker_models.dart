class PickerTemplate {
  final String id;
  final String name;
  final String description;
  final String group;

  const PickerTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.group,
  });
}

class PickerNode {
  final Map<String, dynamic> proxy;
  final String sourceLabel;
  bool selected;

  PickerNode({
    required this.proxy,
    required this.sourceLabel,
    this.selected = false,
  });

  String get name => proxy['name']?.toString() ?? '';
  String get type => proxy['type']?.toString() ?? '';
  String get server => proxy['server']?.toString() ?? '';
  int get port => int.tryParse('${proxy['port'] ?? ''}') ?? 0;
}

class SubscriptionTemplate {
  final String id;
  final String sourceLabel;
  final Map<String, dynamic> config;
  final Set<String> nodeNames;

  const SubscriptionTemplate({
    required this.id,
    required this.sourceLabel,
    required this.config,
    required this.nodeNames,
  });
}

class ParsedSubscription {
  final String format;
  final List<Map<String, dynamic>> nodes;
  final List<String> warnings;
  final Map<String, dynamic>? config;

  const ParsedSubscription({
    required this.format,
    required this.nodes,
    required this.warnings,
    this.config,
  });
}

class SubscriptionResult {
  final int index;
  final String url;
  final String host;
  final bool ok;
  final String format;
  final List<Map<String, dynamic>> nodes;
  final List<String> warnings;
  final int bytes;
  final String? error;
  final SubscriptionTemplate? template;

  const SubscriptionResult({
    required this.index,
    required this.url,
    required this.host,
    required this.ok,
    required this.format,
    required this.nodes,
    required this.warnings,
    required this.bytes,
    this.error,
    this.template,
  });
}

class PickerOptions {
  final bool emoji;
  final bool scv;
  final bool udp;
  final bool sort;
  final bool doh;
  final bool nodeList;

  const PickerOptions({
    this.emoji = true,
    this.scv = true,
    this.udp = false,
    this.sort = false,
    this.doh = false,
    this.nodeList = false,
  });

  PickerOptions copyWith({
    bool? emoji,
    bool? scv,
    bool? udp,
    bool? sort,
    bool? doh,
    bool? nodeList,
  }) {
    return PickerOptions(
      emoji: emoji ?? this.emoji,
      scv: scv ?? this.scv,
      udp: udp ?? this.udp,
      sort: sort ?? this.sort,
      doh: doh ?? this.doh,
      nodeList: nodeList ?? this.nodeList,
    );
  }
}
