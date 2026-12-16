import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/multi_picker/picker_models.dart';
import 'package:fl_clash/views/profiles/multi_picker/picker_recipe.dart';
import 'package:fl_clash/views/profiles/multi_picker/template_engine.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _maxPickerLinks = 20;
const _fetchConcurrency = 4;

class MultiSubscriptionPickerView extends ConsumerStatefulWidget {
  const MultiSubscriptionPickerView({
    super.key,
    this.editProfile,
    this.recipe,
  });

  /// When set, the page edits this picker-generated profile instead of adding one.
  final Profile? editProfile;
  final PickerRecipe? recipe;

  @override
  ConsumerState<MultiSubscriptionPickerView> createState() =>
      _MultiSubscriptionPickerViewState();
}

class _MultiSubscriptionPickerViewState
    extends ConsumerState<MultiSubscriptionPickerView> {
  final _linksController = TextEditingController();
  final _searchController = TextEditingController();
  final _includeController = TextEditingController();
  final _excludeController = TextEditingController(
    text: '过期|剩余|套餐|邮箱|客服|重置',
  );
  final _labelController = TextEditingController(text: 'Clash Picker');

  final _nodes = <PickerNode>[];
  final _subscriptionTemplates = <SubscriptionTemplate>[];
  final _remarkControllers = <String, TextEditingController>{};
  var _results = const <SubscriptionResult>[];
  var _fetching = false;
  var _completed = 0;
  var _total = 0;
  var _saving = false;
  var _templateId = 'common';
  var _options = const PickerOptions();
  var _updatable = true;
  var _customRemarks = false;
  var _appendRemark = false;
  String? _error;
  Set<String>? _pendingSelection;

  @override
  void initState() {
    super.initState();
    final profile = widget.editProfile;
    final recipe = widget.recipe;
    if (profile != null && profile.label.trim().isNotEmpty) {
      _labelController.text = profile.label;
    }
    if (recipe != null) {
      _linksController.text = recipe.links.join('\n');
      _templateId = recipe.templateId;
      _options = recipe.options;
      _appendRemark = recipe.appendRemark;
      _customRemarks = recipe.remarks.isNotEmpty;
      for (final entry in recipe.remarks.entries) {
        _remarkControllers[entry.key] = TextEditingController(text: entry.value);
      }
      _pendingSelection = {
        for (final node in recipe.selected)
          '${node.source}\u0000${node.name}',
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_fetch());
        }
      });
    }
  }

  @override
  void dispose() {
    _linksController.dispose();
    _searchController.dispose();
    _includeController.dispose();
    _excludeController.dispose();
    _labelController.dispose();
    for (final controller in _remarkControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<String> _parseLinks() {
    final seen = <String>{};
    final links = <String>[];
    for (final part in _linksController.text.split(RegExp(r'[\r\n|]+'))) {
      final link = part.trim();
      if (link.isNotEmpty && seen.add(link)) {
        links.add(link);
      }
    }
    return links;
  }

  List<String> _resultHosts() {
    final seen = <String>{};
    return [
      for (final result in _results)
        if (result.ok && seen.add(result.host)) result.host,
    ];
  }

  TextEditingController _remarkControllerFor(String host) =>
      _remarkControllers.putIfAbsent(host, TextEditingController.new);

  Map<String, String> _collectRemarks() {
    if (!_customRemarks) {
      return const {};
    }
    final remarks = <String, String>{};
    final hosts = <String>{..._resultHosts(), ..._remarkControllers.keys};
    for (final host in hosts) {
      final remark = _remarkControllers[host]?.text.trim() ?? '';
      if (remark.isNotEmpty) {
        remarks[host] = remark;
      }
    }
    return remarks;
  }

  Future<void> _fetch() async {
    final l10n = context.appLocalizations;
    final links = _parseLinks();
    if (links.isEmpty) {
      setState(() => _error = l10n.emptyTip(l10n.link));
      return;
    }
    if (links.length > _maxPickerLinks) {
      setState(() => _error = l10n.pickerLinksMax);
      return;
    }
    final hasPrevious = _nodes.isNotEmpty;
    final previousSelection = <String>{
      for (final node in _nodes)
        if (node.selected) '${node.sourceLabel}\u0000${node.name}',
    };
    setState(() {
      _error = null;
      _fetching = true;
      _completed = 0;
      _total = links.length;
      _results = const [];
      _nodes.clear();
    });
    final results = List<SubscriptionResult?>.filled(links.length, null);
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final index = next;
        if (index >= links.length) {
          return;
        }
        next += 1;
        final result = await fetchPickerSubscription(index, links[index]);
        results[index] = result;
        if (!mounted) {
          return;
        }
        setState(() => _completed += 1);
      }
    }

    await Future.wait([
      for (var i = 0; i < _fetchConcurrency && i < links.length; i++) worker(),
    ]);
    if (!mounted) {
      return;
    }
    final completed = results.nonNulls.toList();
    final pending = hasPrevious ? previousSelection : _pendingSelection;
    _pendingSelection = null;
    setState(() {
      _fetching = false;
      _completed = links.length;
      _results = completed;
      _nodes
        ..clear()
        ..addAll([
          for (final result in completed)
            if (result.ok)
              for (final proxy in result.nodes)
                PickerNode(
                  proxy: proxy,
                  sourceLabel: result.host,
                  selected: pending == null
                      ? true
                      : pending.contains(
                          '${result.host}\u0000${'${proxy['name'] ?? ''}'.trim()}',
                        ),
                ),
        ]);
      if (pending == null) {
        for (final node in _nodes) {
          if (!_matchesRuleFilters(node)) {
            node.selected = false;
          }
        }
      }
      _subscriptionTemplates
        ..clear()
        ..addAll([
          for (final result in completed)
            if (result.template != null) result.template!,
        ]);
      if (_templateId.startsWith('sub:') &&
          !_subscriptionTemplates.any((item) => item.id == _templateId)) {
        _templateId = 'common';
      }
      if (completed.every((result) => !result.ok)) {
        _error = l10n.pickerFetchAllFailed;
      }
    });
  }

  RegExp? _tryRegex(String source) {
    final pattern = source.trim();
    if (pattern.isEmpty) {
      return null;
    }
    try {
      return RegExp(pattern, caseSensitive: false);
    } on FormatException {
      return null;
    }
  }

  String? _regexError(AppLocalizations l10n) {
    for (final source in [
      _includeController.text.trim(),
      _excludeController.text.trim(),
    ]) {
      if (source.isEmpty) {
        continue;
      }
      try {
        RegExp(source, caseSensitive: false);
      } on FormatException {
        return l10n.pickerInvalidRegex(source);
      }
    }
    return null;
  }

  bool _matchesRuleFilters(PickerNode node) {
    final include = _tryRegex(_includeController.text);
    final exclude = _tryRegex(_excludeController.text);
    return (include == null || include.hasMatch(node.name)) &&
        (exclude == null || !exclude.hasMatch(node.name));
  }

  void _handleRuleFilterChanged() {
    setState(() {
      for (final node in _nodes) {
        if (!_matchesRuleFilters(node)) {
          node.selected = false;
        }
      }
    });
  }

  List<PickerNode> _visibleNodes() {
    final query = _searchController.text.trim().toLowerCase();
    return [
      for (final node in _nodes)
        if (_matchesRuleFilters(node) &&
            (query.isEmpty ||
                '${node.name} ${node.type} ${node.server} ${node.sourceLabel}'
                    .toLowerCase()
                    .contains(query)))
          node,
    ];
  }

  List<PickerTemplate> _subscriptionTemplateOptions(AppLocalizations l10n) {
    return [
      for (final template in _subscriptionTemplates)
        PickerTemplate(
          id: template.id,
          name: l10n.pickerSubscriptionTemplate(template.sourceLabel),
          description: l10n.pickerSubscriptionTemplateDesc,
          group: 'subscription',
        ),
    ];
  }

  PickerTemplate _templateView(String id, AppLocalizations l10n) {
    if (id.startsWith('sub:')) {
      for (final template in _subscriptionTemplates) {
        if (template.id == id) {
          return PickerTemplate(
            id: template.id,
            name: l10n.pickerSubscriptionTemplate(template.sourceLabel),
            description: l10n.pickerSubscriptionTemplateDesc,
            group: 'subscription',
          );
        }
      }
    }
    return pickerTemplateById(id);
  }

  void _updateOptions(PickerOptions options) {
    setState(() => _options = options);
  }

  void _toggleNode(PickerNode node) {
    setState(() => node.selected = !node.selected);
  }

  void _selectVisible(List<PickerNode> visible) {
    setState(() {
      for (final node in visible) {
        node.selected = true;
      }
    });
  }

  void _clearSelection() {
    setState(() {
      for (final node in _nodes) {
        node.selected = false;
      }
    });
  }

  Future<void> _pickTemplate() async {
    final l10n = context.appLocalizations;
    final builtInAndAcl = await listPickerTemplates();
    if (!mounted) {
      return;
    }
    final templates = [
      ..._subscriptionTemplateOptions(l10n),
      ...builtInAndAcl,
    ];
    PickerTemplate selected = templates.first;
    for (final template in templates) {
      if (template.id == _templateId) {
        selected = template;
        break;
      }
    }
    final subscriptionTemplates = [
      for (final template in templates)
        if (template.group == 'subscription') template,
    ];
    final chosen = await showNestedSheet<PickerTemplate>(
      context,
      builder: (sheetContext) => SelectionSheet<PickerTemplate>(
        title: l10n.pickerTemplate,
        sections: [
          SelectionSection(
            label: l10n.pickerBuiltinGroup,
            items: [
              for (final template in templates)
                if (template.group == 'builtin') template,
            ],
            subtitleBuilder: (_, template) => template.description,
          ),
          if (subscriptionTemplates.isNotEmpty)
            SelectionSection(
              label: l10n.pickerSubscriptionGroup,
              items: subscriptionTemplates,
              subtitleBuilder: (_, template) => template.description,
            ),
          SelectionSection(
            label: 'ACL4SSR',
            items: [
              for (final template in templates)
                if (template.group == 'acl4ssr') template,
            ],
            subtitleBuilder: (_, template) => template.description,
          ),
        ],
        labelBuilder: (template) => template.name,
        selectedOf: (_) => selected,
        onSelected: (template) => Navigator.of(sheetContext).pop(template),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _templateId = chosen.id);
    }
  }

  Future<void> _generate() async {
    final l10n = context.appLocalizations;
    final selected = [
      for (final node in _nodes)
        if (node.selected && _matchesRuleFilters(node)) node,
    ];
    if (selected.isEmpty) {
      setState(() => _error = l10n.pickerNoNodesSelected);
      return;
    }
    SubscriptionTemplate? subscriptionTemplate;
    if (_templateId.startsWith('sub:')) {
      for (final template in _subscriptionTemplates) {
        if (template.id == _templateId) {
          subscriptionTemplate = template;
          break;
        }
      }
    }
    final label = _labelController.text.trim().isEmpty
        ? l10n.multiSubscriptionPicker
        : _labelController.text.trim();
    final links = _parseLinks();
    final remarks = _collectRemarks();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final String yaml;
      try {
        yaml = await generatePickerConfig(
          selected,
          templateId: _templateId,
          options: _options,
          subscriptionTemplate: subscriptionTemplate,
          sourceRemarks: remarks,
          appendSourceRemark: _appendRemark,
        );
      } catch (error) {
        if (mounted) {
          setState(() {
            _saving = false;
            _error = userFacingErrorMessage(error, l10n);
          });
        }
        return;
      }
      if (!mounted) {
        return;
      }
      final recipe = _updatable && links.isNotEmpty
          ? PickerRecipe(
              links: links,
              selected: [
                for (final node in selected)
                  PickerRecipeNode(
                    source: node.sourceLabel,
                    name: node.name.trim(),
                  ),
              ],
              templateId: _templateId,
              options: _options,
              remarks: remarks,
              appendRemark: _appendRemark,
            )
          : null;
      final actions = ref.read(profilesActionProvider.notifier);
      final editing = widget.editProfile;
      final profile = editing != null
          ? await actions.updateProfileFromPicker(
              profile: editing,
              label: label,
              yaml: yaml,
              recipe: recipe,
            )
          : await actions.addProfileFromPicker(
              label: label,
              yaml: yaml,
              recipe: recipe,
            );
      if (profile == null) {
        if (mounted) {
          setState(() => _saving = false);
        }
        return;
      }
      dialogs.showBanner(l10n.pickerSaved(profile.realLabel));
      if (mounted) {
        Navigator.of(context).pop(profile);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = userFacingErrorMessage(error, l10n);
        });
      }
    }
  }

  Widget _buildSwitchRow({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return FormRow(
      title: title,
      onPressed: () => onChanged(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    );
  }

  Widget _buildResults(BuildContext context) {
    final scheme = context.colorScheme;
    final caption = AppTextStyle.footnote
        .of(context)
        .copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          for (final result in _results)
            Text(
              result.ok
                  ? context.appLocalizations.pickerResultOk(
                      result.host,
                      result.format,
                      result.nodes.length,
                    )
                  : context.appLocalizations.pickerResultFailed(
                      result.host,
                      result.error ?? '',
                    ),
              style: result.ok
                  ? caption
                  : caption.copyWith(color: scheme.error),
            ),
        ],
      ),
    );
  }

  Widget _buildNodeRow(PickerNode node) {
    return DecorationListItem(
      leading: Checkbox(
        value: node.selected,
        onChanged: (_) => _toggleNode(node),
      ),
      title: TooltipText(
        text: Text(
          node.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      subtitle: TooltipLabel(
        '${node.type.toUpperCase()} · ${node.sourceLabel}',
      ),
      onPressed: () => _toggleNode(node),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final visibleNodes = _visibleNodes();
    final selectedCount = _nodes.where((node) => node.selected).length;
    final currentTemplate = _templateView(_templateId, l10n);
    final error = _error ?? _regexError(l10n);
    final editing = widget.editProfile != null;
    return Scaffold(
      title: editing ? l10n.edit : l10n.multiSubscriptionPicker,
      isLoading: _saving,
      body: Builder(
        builder: (context) {
          final hint = AppTextStyle.footnote
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant);
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: context.listInsets.page(
                    top: context.sectionsTopPadding,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ErrorBanner(message: error),
                      generateSection(
                        title: l10n.pickerSubscriptionLinks,
                        items: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                            child: TextFormField(
                              controller: _linksController,
                              minLines: 3,
                              maxLines: 8,
                              keyboardType: TextInputType.multiline,
                              autocorrect: false,
                              enableIMEPersonalizedLearning: false,
                              decoration: InputDecoration(
                                hintText: l10n.pickerSubscriptionLinksHint,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Row(
                          spacing: 12,
                          children: [
                            FilledButton(
                              onPressed: _fetching ? null : _fetch,
                              child: Text(
                                _fetching
                                    ? l10n.pickerFetching
                                    : l10n.pickerFetch,
                              ),
                            ),
                            if (_fetching)
                              Text(
                                l10n.pickerFetchingProgress(
                                  _completed,
                                  _total,
                                ),
                                style: hint,
                              ),
                          ],
                        ),
                      ),
                      if (_results.isNotEmpty) _buildResults(context),
                      if (_nodes.isNotEmpty) ...[
                        generateSection(
                          items: [
                            FormRow(
                              title: l10n.search,
                              trailing: FormRowTextField(
                                controller: _searchController,
                                hintText: l10n.pickerSearchHint,
                                autocorrect: false,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            FormRow(
                              title: l10n.pickerIncludeRegex,
                              trailing: FormRowTextField(
                                controller: _includeController,
                                hintText: '.*',
                                autocorrect: false,
                                enableIMEPersonalizedLearning: false,
                                onChanged: (_) => _handleRuleFilterChanged(),
                              ),
                            ),
                            FormRow(
                              title: l10n.pickerExcludeRegex,
                              trailing: FormRowTextField(
                                controller: _excludeController,
                                hintText:
                                    '过期|剩余|套餐|邮箱|客服|重置',
                                autocorrect: false,
                                enableIMEPersonalizedLearning: false,
                                onChanged: (_) => _handleRuleFilterChanged(),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
                            children: [
                              TextButton(
                                onPressed: visibleNodes.isEmpty
                                    ? null
                                    : () => _selectVisible(visibleNodes),
                                child: Text(l10n.pickerSelectVisible),
                              ),
                              TextButton(
                                onPressed: _clearSelection,
                                child: Text(l10n.pickerClearSelection),
                              ),
                              const Spacer(),
                              Text(
                                l10n.pickerSelectedCount(
                                  selectedCount,
                                  _nodes.length,
                                ),
                                style: hint,
                              ),
                            ],
                          ),
                        ),
                      ],
                      generateSection(
                        items: [
                          FormRow(
                            title: l10n.pickerTemplate,
                            trailing: Text(currentTemplate.name),
                            onPressed: _pickTemplate,
                          ),
                          _buildSwitchRow(
                            title: l10n.pickerEmoji,
                            value: _options.emoji,
                            onChanged: (value) => _updateOptions(
                              _options.copyWith(emoji: value),
                            ),
                          ),
                          _buildSwitchRow(
                            title: l10n.pickerSkipCertVerify,
                            value: _options.scv,
                            onChanged: (value) => _updateOptions(
                              _options.copyWith(scv: value),
                            ),
                          ),
                          _buildSwitchRow(
                            title: l10n.pickerUdp,
                            value: _options.udp,
                            onChanged: (value) => _updateOptions(
                              _options.copyWith(udp: value),
                            ),
                          ),
                          _buildSwitchRow(
                            title: l10n.pickerSort,
                            value: _options.sort,
                            onChanged: (value) => _updateOptions(
                              _options.copyWith(sort: value),
                            ),
                          ),
                          _buildSwitchRow(
                            title: l10n.pickerDoh,
                            value: _options.doh,
                            onChanged: (value) => _updateOptions(
                              _options.copyWith(doh: value),
                            ),
                          ),
                          _buildSwitchRow(
                            title: l10n.pickerNodeListOnly,
                            value: _options.nodeList,
                            onChanged: (value) => _updateOptions(
                              _options.copyWith(nodeList: value),
                            ),
                          ),
                        ],
                      ),
                      generateSection(
                        items: [
                          _buildSwitchRow(
                            title: l10n.pickerUpdatable,
                            value: _updatable,
                            onChanged: (value) =>
                                setState(() => _updatable = value),
                          ),
                          _buildSwitchRow(
                            title: l10n.pickerCustomRemark,
                            value: _customRemarks,
                            onChanged: (value) =>
                                setState(() => _customRemarks = value),
                          ),
                          if (_customRemarks && _results.isNotEmpty)
                            for (final host in _resultHosts())
                              FormRow(
                                title: host,
                                trailing: FormRowTextField(
                                  controller: _remarkControllerFor(host),
                                  hintText: l10n.pickerRemarkHint,
                                  autocorrect: false,
                                  enableIMEPersonalizedLearning: false,
                                  inputFormatters: TextInputLimits.limit(
                                    TextInputLimits.name,
                                  ),
                                ),
                              ),
                          _buildSwitchRow(
                            title: l10n.pickerAppendRemark,
                            value: _appendRemark,
                            onChanged: (value) =>
                                setState(() => _appendRemark = value),
                          ),
                        ],
                        footer: l10n.pickerUpdatableDesc,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: FormRow(
                          title: l10n.pickerProfileName,
                          trailing: FormRowTextField(
                            controller: _labelController,
                            hintText: l10n.pickerProfileName,
                            autocorrect: false,
                            inputFormatters: TextInputLimits.limit(
                              TextInputLimits.name,
                            ),
                          ),
                        ),
                      ),
                      if (_nodes.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Text(
                            l10n.pickerNodesEmpty,
                            textAlign: TextAlign.center,
                            style: hint,
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: FilledButton(
                          onPressed: _saving || _fetching ? null : _generate,
                          child: Text(
                            editing ? l10n.save : l10n.pickerGenerate,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: context.listInsets.page(),
                sliver: generateSliverSection<PickerNode>(
                  title: visibleNodes.isEmpty ? null : l10n.nodes,
                  items: visibleNodes,
                  itemBuilder: _buildNodeRow,
                  last: true,
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(height: 16 + context.bottomInset),
              ),
            ],
          );
        },
      ),
    );
  }
}
