import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/profiles/multi_picker/picker_models.dart';
import 'package:fl_clash/views/profiles/multi_picker/subscription_parser.dart';
import 'package:fl_clash/views/profiles/multi_picker/template_engine.dart';

const _maxRecipeLinks = 20;
const _recipeFetchConcurrency = 4;

class PickerRecipeNode {
  final String source;
  final String name;

  const PickerRecipeNode({required this.source, required this.name});

  Map<String, dynamic> toJson() => {'source': source, 'name': name};

  static PickerRecipeNode? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final source = '${value['source'] ?? ''}'.trim();
    final name = '${value['name'] ?? ''}'.trim();
    if (source.isEmpty || name.isEmpty) {
      return null;
    }
    return PickerRecipeNode(source: source, name: name);
  }
}

class PickerRecipe {
  final List<String> links;
  final List<PickerRecipeNode> selected;
  final String templateId;
  final PickerOptions options;
  final Map<String, String> remarks;
  final bool appendRemark;

  const PickerRecipe({
    required this.links,
    required this.selected,
    required this.templateId,
    required this.options,
    this.remarks = const {},
    this.appendRemark = false,
  });

  Map<String, dynamic> toJson() => {
    'version': 1,
    'links': links,
    'selected': [for (final node in selected) node.toJson()],
    'templateId': templateId,
    'options': {
      'emoji': options.emoji,
      'scv': options.scv,
      'udp': options.udp,
      'sort': options.sort,
      'doh': options.doh,
      'nodeList': options.nodeList,
    },
    'remarks': remarks,
    'appendRemark': appendRemark,
  };

  static PickerRecipe? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final rawLinks = value['links'];
    final links = <String>[
      if (rawLinks is List)
        for (final item in rawLinks)
          if ('$item'.trim().isNotEmpty) '$item'.trim(),
    ];
    if (links.isEmpty) {
      return null;
    }
    final selected = <PickerRecipeNode>[];
    final rawSelected = value['selected'];
    if (rawSelected is List) {
      for (final item in rawSelected) {
        final node = PickerRecipeNode.fromJson(item);
        if (node != null) {
          selected.add(node);
        }
      }
    }
    final rawOptions = value['options'];
    final options = rawOptions is Map
        ? PickerOptions(
            emoji: rawOptions['emoji'] != false,
            scv: rawOptions['scv'] != false,
            udp: rawOptions['udp'] == true,
            sort: rawOptions['sort'] == true,
            doh: rawOptions['doh'] == true,
            nodeList: rawOptions['nodeList'] == true,
          )
        : const PickerOptions();
    final remarks = <String, String>{};
    final rawRemarks = value['remarks'];
    if (rawRemarks is Map) {
      rawRemarks.forEach((key, item) {
        final text = '$item'.trim();
        if (text.isNotEmpty) {
          remarks['$key'] = text;
        }
      });
    }
    return PickerRecipe(
      links: links,
      selected: selected,
      templateId: '${value['templateId'] ?? 'common'}',
      options: options,
      remarks: remarks,
      appendRemark: value['appendRemark'] == true,
    );
  }
}

Future<String> _recipePath(int profileId) async {
  final directory = await appPath.profilesPath;
  return '$directory${Platform.pathSeparator}$profileId.picker.json';
}

Future<void> savePickerRecipe(int profileId, PickerRecipe recipe) async {
  final path = await _recipePath(profileId);
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.safeWriteAsString(jsonEncode(recipe.toJson()));
}

Future<PickerRecipe?> readPickerRecipe(int profileId) async {
  try {
    final path = await _recipePath(profileId);
    final file = File(path);
    if (!await file.exists()) {
      return null;
    }
    return PickerRecipe.fromJson(jsonDecode(await file.readAsString()));
  } catch (_) {
    return null;
  }
}

Future<void> deletePickerRecipe(int profileId) async {
  try {
    final path = await _recipePath(profileId);
    final file = File(path);
    if (await file.exists()) {
      await file.safeDelete();
    }
  } catch (_) {}
}

Future<SubscriptionResult> fetchPickerSubscription(int index, String url) async {
  final uri = Uri.tryParse(url);
  final host = uri == null || uri.host.isEmpty ? url : uri.host;
  SubscriptionResult fail(String message, {int bytes = 0}) =>
      SubscriptionResult(
        index: index,
        url: url,
        host: host,
        ok: false,
        format: '',
        nodes: const [],
        warnings: const [],
        bytes: bytes,
        error: message,
      );
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return fail('无效链接');
  }
  try {
    final response = await request
        .getFileResponseForUrl(url)
        .timeout(const Duration(seconds: 30));
    final data = decompressUnlabeled(response.data ?? Uint8List(0));
    final text = utf8.decode(data, allowMalformed: true);
    final parsed = parseSubscriptionContent(text, fallbackName: host);
    if (parsed.nodes.isEmpty) {
      return fail(
        parsed.warnings.isEmpty ? '未解析到可用节点' : parsed.warnings.join('；'),
        bytes: data.length,
      );
    }
    final config = parsed.config;
    final template = config == null
        ? null
        : SubscriptionTemplate(
            id: 'sub:$index:$host',
            sourceLabel: host,
            config: config,
            nodeNames: {
              for (final node in parsed.nodes) '${node['name'] ?? ''}'.trim(),
            },
          );
    return SubscriptionResult(
      index: index,
      url: url,
      host: host,
      ok: true,
      format: parsed.format,
      nodes: parsed.nodes,
      warnings: parsed.warnings,
      bytes: data.length,
      template: template,
    );
  } catch (error) {
    return fail(compactError(error));
  }
}

Future<List<SubscriptionResult>> fetchPickerSubscriptions(
  List<String> links,
) async {
  final results = List<SubscriptionResult?>.filled(links.length, null);
  var next = 0;
  Future<void> worker() async {
    while (true) {
      final index = next;
      if (index >= links.length) {
        return;
      }
      next += 1;
      results[index] = await fetchPickerSubscription(index, links[index]);
    }
  }

  await Future.wait([
    for (var i = 0; i < _recipeFetchConcurrency && i < links.length; i++)
      worker(),
  ]);
  return results.nonNulls.toList();
}

Future<String> generatePickerYamlFromRecipe(PickerRecipe recipe) async {
  if (recipe.links.isEmpty) {
    throw const MessageException('更新配置失败：没有订阅链接');
  }
  if (recipe.links.length > _maxRecipeLinks) {
    throw const MessageException('更新配置失败：订阅链接超过 20 个');
  }
  final results = await fetchPickerSubscriptions(recipe.links);
  final wanted = <String>{
    for (final node in recipe.selected) '${node.source}\u0000${node.name}',
  };
  final selected = <PickerNode>[];
  SubscriptionTemplate? subscriptionTemplate;
  for (final result in results) {
    if (!result.ok) {
      continue;
    }
    if (result.template != null && result.template!.id == recipe.templateId) {
      subscriptionTemplate = result.template;
    }
    for (final proxy in result.nodes) {
      final name = '${proxy['name'] ?? ''}'.trim();
      if (wanted.contains('${result.host}\u0000$name')) {
        selected.add(PickerNode(proxy: proxy, sourceLabel: result.host));
      }
    }
  }
  if (selected.isEmpty) {
    final failed = results.every((result) => !result.ok);
    throw MessageException(
      failed
          ? '更新配置失败：所有订阅均拉取失败'
          : '更新配置失败：原选中的节点已不存在，请重新生成配置',
    );
  }
  return generatePickerConfig(
    selected,
    templateId: recipe.templateId,
    options: recipe.options,
    subscriptionTemplate: subscriptionTemplate,
    sourceRemarks: recipe.remarks,
    appendSourceRemark: recipe.appendRemark,
  );
}
