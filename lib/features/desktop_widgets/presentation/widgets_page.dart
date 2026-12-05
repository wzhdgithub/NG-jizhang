import 'dart:async';
import 'dart:convert';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/desktop_widgets/application/widget_data.dart';
import 'package:accounting/features/desktop_widgets/application/widget_lifecycle.dart';
import 'package:accounting/features/ledger/application/insight_view_models.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

const _names = <String, (String, String)>{
  'quick': ('记一笔', 'Quick entry'),
  'capture': ('识图记账', 'Scan receipt'),
  'today': ('今日支出', 'Today’s expenses'),
  'monthly': ('月度收支', 'Monthly cash flow'),
  'budget': ('预算进度', 'Budget progress'),
  'diary': ('记账日记', 'Bookkeeping diary'),
  'trend': ('消费趋势', 'Spending trend'),
  'assets': ('资产概览', 'Net assets'),
  'categories': ('消费分类', 'Spending categories'),
  'recent': ('最近账单', 'Recent bills'),
  'tools': ('快捷记账工具栏', 'Quick entry toolbar'),
  'goal': ('攒钱目标', 'Savings goal'),
};

const _themes = <String, (String, String)>{
  'dynamic': ('莫奈动态取色', 'Material You'),
  'plain': ('纯色极简', 'Minimal'),
  'dark': ('深色质感', 'Dark texture'),
  'soft': ('柔和配色', 'Soft tones'),
  'glass': ('半透明仿玻璃', 'Translucent glass'),
  'image': ('自定义图片', 'Custom image'),
};

const _groups = [
  ['today', 'monthly', 'budget', 'goal'],
  ['trend', 'assets', 'categories', 'diary', 'recent'],
  ['quick', 'capture', 'tools'],
];

typedef _WidgetSize = ({int w, int h, String label});
const _compact = (w: 158, h: 152, label: '2 × 2');
const _wide = (w: 300, h: 152, label: '4 × 2');
List<_WidgetSize> _sizes(String kind) => switch (kind) {
  'quick' => [(w: 234, h: 67, label: '3 × 1'), _wide],
  'capture' => [(w: 150, h: 70, label: '2 × 1'), _compact],
  'tools' => [(w: 300, h: 72, label: '4 × 1'), _wide],
  'today' => [_compact],
  'monthly' => [_wide],
  'recent' => [_wide, (w: 300, h: 306, label: '4 × 4')],
  _ => [_compact, _wide],
};

final _instancesProvider = FutureProvider.autoDispose((ref) async {
  ref.watch(widgetCatalogRevisionProvider);
  final raw = await widgetChannel.invokeMethod<String>('instances');
  return (jsonDecode(raw ?? '{}') as Map<String, dynamic>)
      .cast<String, WidgetJson>();
});
final _statusProvider = FutureProvider.autoDispose((ref) {
  ref.watch(widgetCatalogRevisionProvider);
  return widgetChannel.invokeMapMethod<String, Object?>('status');
});

final _previewData = FutureProvider.autoDispose
    .family<WidgetJson, ({String config, String language})>((
      ref,
      request,
    ) async {
      ref.watch(ledgerRevisionProvider);
      ref.watch(catalogRevisionProvider);
      ref.watch(budgetRevisionProvider);
      final config = jsonDecode(request.config) as WidgetJson;
      if (!widgetHasData(config['kind'] as String)) return {};
      final data = WidgetData(
        ref.watch(ledgerDatabaseProvider),
        ref.watch(ledgerRepositoryProvider),
        DateTime.now(),
        request.language,
      );
      return (await data.batch({'preview': config}))['preview']!;
    });

final _galleryData = FutureProvider.autoDispose
    .family<Map<String, WidgetJson>, ({String language, String configs})>((
      ref,
      request,
    ) {
      ref.watch(ledgerRevisionProvider);
      ref.watch(catalogRevisionProvider);
      ref.watch(budgetRevisionProvider);
      return WidgetData(
        ref.watch(ledgerDatabaseProvider),
        ref.watch(ledgerRepositoryProvider),
        DateTime.now(),
        request.language,
      ).batch(
        (jsonDecode(request.configs) as Map<String, dynamic>)
            .cast<String, WidgetJson>(),
      );
    });

class WidgetsPage extends ConsumerStatefulWidget {
  const WidgetsPage({
    super.key,
    this.initialId,
    this.initialKind,
    this.host = false,
  });
  final String? initialKind;
  final int? initialId;
  final bool host;

  @override
  ConsumerState<WidgetsPage> createState() => _WidgetsPageState();
}

class _WidgetsPageState extends ConsumerState<WidgetsPage> {
  late String _kind = _names.containsKey(widget.initialKind)
      ? widget.initialKind!
      : 'today';
  WidgetJson _draft = {};
  String? _instance;
  int _category = 0;
  int _size = 0;
  bool _mine = false;
  int? _openSettings;
  bool _cropping = false;
  bool _busy = false;
  bool _requestedPin = false;
  bool _appliedInitial = false;
  String? _message;
  Offset _cropOrigin = Offset.zero;
  double _zoomOrigin = 100;
  final _galleryScroll = ScrollController();

  bool get _zh => context.strings.localeName.startsWith('zh');
  String get _language => _zh ? 'zh' : 'en';
  bool get _editing =>
      widget.initialKind != null || widget.initialId != null || widget.host;
  String _text(String zh, String en) => _zh ? zh : en;
  String _name(String key) => _label(_names[key]!);
  String _label((String, String) pair) => _zh ? pair.$1 : pair.$2;

  void _change(String key, Object? value) => setState(() {
    if (value == null) {
      _draft.remove(key);
    } else {
      _draft[key] = value;
    }
    _message = null;
  });

  void _back() {
    if (widget.host) {
      unawaited(widgetChannel.invokeMethod<void>('closeConfiguration'));
    } else {
      ledgerBack(context);
    }
  }

  @override
  void dispose() {
    _galleryScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final instances = ref.watch(_instancesProvider);
    if (!_editing) return _catalog(instances);
    if (widget.initialId case final id?) {
      if (!_appliedInitial) {
        final saved = instances.value?[id.toString()];
        if (saved != null) {
          _appliedInitial = true;
          _kind = saved['kind'] as String;
          _instance = id.toString();
          _draft = {...saved}
            ..remove('width')
            ..remove('height');
        } else {
          return PopScope<void>(
            canPop: !widget.host,
            onPopInvokedWithResult: (popped, _) {
              if (!popped && widget.host) _back();
            },
            child: LedgerScroll(
              heading: PageHeading(
                title: _text('小组件编辑器', 'Widget editor'),
                onBack: _back,
              ),
              children: [
                LedgerStatus(
                  instances.isLoading
                      ? context.strings.pleaseWait
                      : _text(
                          '找不到这个桌面实例',
                          'This widget is no longer on the home screen',
                        ),
                ),
              ],
            ),
          );
        }
      }
    }
    return _editor();
  }

  Widget _catalog(AsyncValue<Map<String, WidgetJson>> instances) {
    final sections = [
      (0, _text('全部', 'All')),
      (1, _text('概览', 'Overview')),
      (2, _text('分析', 'Insights')),
      (3, _text('快记', 'Shortcuts')),
    ];
    final kinds = _category == 0
        ? [
            'today',
            'budget',
            'monthly',
            'trend',
            'assets',
            'recent',
            'categories',
            'diary',
            'goal',
            'tools',
            'quick',
            'capture',
          ]
        : _groups[_category - 1];
    final entries = instances.value ?? const <String, WidgetJson>{};
    final data = _mine
        ? entries
        : {
            for (final kind in widgetKinds)
              kind: <String, Object?>{'kind': kind},
          };
    final snapshots = data.isEmpty
        ? const AsyncData<Map<String, WidgetJson>>({})
        : ref.watch(
            _galleryData((
              language: _language,
              configs: jsonEncode({
                for (final entry in data.entries)
                  entry.key: _scope(entry.value),
              }),
            )),
          );
    final rows = <List<String>>[];
    if (_mine) {
      rows.addAll(entries.keys.map((id) => [id]));
    } else {
      List<String> pair = [];
      for (final kind in kinds) {
        if (_sizes(kind).first.w >= 220) {
          if (pair.isNotEmpty) rows.add(pair);
          pair = [];
          rows.add([kind]);
        } else {
          pair.add(kind);
          if (pair.length == 2) {
            rows.add(pair);
            pair = [];
          }
        }
      }
      if (pair.isNotEmpty) rows.add(pair);
    }
    return LedgerScroll.slivers(
      controller: _galleryScroll,
      heading: PageHeading(
        title: _text('桌面小组件', 'Home screen widgets'),
        onBack: _back,
      ),
      slivers: [
        PinnedHeaderSliver(
          child: ColoredBox(
            color: context.tones.background,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _tabs(
                  [
                    (false, _text('小组件商店', 'Gallery')),
                    (true, _text('我的小组件', 'My widgets')),
                  ],
                  _mine,
                  (value) {
                    if (_galleryScroll.hasClients) _galleryScroll.jumpTo(0);
                    setState(() => _mine = value);
                  },
                ),
                if (!_mine)
                  Padding(
                    padding: const EdgeInsets.only(top: LedgerSpace.xs),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (key, name) in sections)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: LedgerSpace.xs,
                              ),
                              child: _chip(name, _category == key, () {
                                if (_galleryScroll.hasClients) {
                                  _galleryScroll.jumpTo(0);
                                }
                                setState(() => _category = key);
                              }),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_mine && entries.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: LedgerSpace.xl),
              child: LedgerStatus(
                instances.isLoading
                    ? context.strings.pleaseWait
                    : instances.hasError
                    ? context.strings.loadFailure
                    : _text(
                        '还没有桌面实例。可从商店选择组件，或长按桌面手动添加。',
                        'No widgets yet. Choose one in the gallery or add it from your launcher.',
                      ),
              ),
            ),
          )
        else
          SliverList.builder(
            key: ValueKey((_mine, _category)),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              return LedgerReveal(
                child: Padding(
                  padding: const EdgeInsets.only(top: LedgerSpace.md),
                  child: _mine
                      ? _instanceCard(
                          row.single,
                          entries[row.single]!,
                          snapshots,
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _catalogCard(row.first, snapshots)),
                            if (row.length == 2) ...[
                              const SizedBox(width: LedgerSpace.sm),
                              Expanded(
                                child: _catalogCard(row.last, snapshots),
                              ),
                            ] else if (_sizes(row.first).first.w < 220) ...[
                              const SizedBox(width: LedgerSpace.sm),
                              const Spacer(),
                            ],
                          ],
                        ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _catalogCard(String kind, AsyncValue<Map<String, WidgetJson>> data) {
    final sizes = _sizes(kind);
    final dimensions = sizes.map((size) => size.label).join('  /  ');
    return _hit(
      () => context.push('/widgets?kind=$kind'),
      label: '${_name(kind)} · $dimensions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _thumbnail(kind, sizes.first, '{"kind":"$kind"}', data, kind),
          const SizedBox(height: LedgerSpace.xs),
          Text(_name(kind), style: LedgerType.item(context.tones.ink)),
          Text(dimensions, style: LedgerType.label(context.tones.muted)),
        ],
      ),
    );
  }

  Widget _instanceCard(
    String id,
    WidgetJson saved,
    AsyncValue<Map<String, WidgetJson>> data,
  ) {
    final kind = saved['kind'] as String;
    final size = _instanceSize(saved) ?? _sizes(kind).first;
    final theme = _themes[saved['theme']] ?? _themes['plain']!;
    return _hit(
      () => context.push('/widgets?instance=$id'),
      label: '${_name(kind)} · ${_text('编辑', 'Edit')}',
      child: Row(
        children: [
          SizedBox(
            width: 108,
            child: _thumbnail(kind, size, jsonEncode(saved), data, id),
          ),
          const SizedBox(width: LedgerSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_name(kind), style: LedgerType.item(context.tones.ink)),
                Text(
                  '${_label(theme)} · ${size.label}',
                  style: LedgerType.label(context.tones.muted),
                ),
              ],
            ),
          ),
          GlyphIcon(
            Glyphs.chevronForward,
            size: 18,
            color: context.tones.muted,
          ),
        ],
      ),
    );
  }

  _WidgetSize? _instanceSize(WidgetJson? saved) {
    final w = saved?['width'] as int?;
    final h = saved?['height'] as int?;
    if (w == null || h == null) return null;
    return (w: w, h: h, label: _text('桌面尺寸', 'On home screen'));
  }

  Widget _thumbnail(
    String kind,
    _WidgetSize size,
    String config,
    AsyncValue<Map<String, WidgetJson>> data,
    String key,
  ) {
    final snapshot = data.value?[key];
    return snapshot == null
        ? AspectRatio(
            aspectRatio: size.w / size.h,
            child: Center(
              child: Text(
                data.hasError
                    ? context.strings.loadFailure
                    : context.strings.pleaseWait,
                style: LedgerType.label(context.tones.muted),
              ),
            ),
          )
        : _WidgetPreview(
            kind: kind,
            size: size,
            config: config,
            data: jsonEncode(snapshot),
            fill: true,
          );
  }

  WidgetJson _scope(WidgetJson config) => {
    for (final key in [
      'kind',
      'book',
      'currency',
      'period',
      'budget',
      'target',
      'wallet',
      'goal',
    ])
      if (config.containsKey(key)) key: config[key],
  };

  Widget _editor() {
    final statusValue = widget.host ? null : ref.watch(_statusProvider).value;
    final books =
        ref.watch(bookProfilesProvider).value ?? const <BookProfile>[];
    final actual = _instanceSize(
      ref.watch(_instancesProvider).value?[_instance],
    );
    final sizes = [?actual, ..._sizes(_kind)];
    final choice = sizes[_size.clamp(0, sizes.length - 1)];
    final config = {..._draft, 'kind': _kind};
    final snapshot = ref.watch(
      _previewData((config: jsonEncode(_scope(config)), language: _language)),
    );
    final state = statusValue?['state'] as String?;
    final supported = statusValue?['supported'] != false;
    final relevantStatus =
        !supported ||
        _requestedPin ||
        state == 'submitted' ||
        state == 'unknown';
    final editingExisting = _instance != null;
    final footer = editingExisting || !widget.host
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              LedgerStatus(
                _message ??
                    (widget.host || !relevantStatus
                        ? null
                        : _status(!supported ? 'unsupported' : state)),
              ),
              if (!widget.host && (state == 'submitted' || state == 'unknown'))
                _setting(
                  _text('检查添加结果', 'Check placement'),
                  _text('结束等待', 'End waiting'),
                  _busy
                      ? null
                      : () => _act(() async {
                          await widgetChannel.invokeMethod<String>('check');
                          return null;
                        }),
                ),
              LedgerButton(
                label: editingExisting
                    ? _text('保存小组件', 'Save widget')
                    : _text('添加到桌面', 'Add to home screen'),
                glyph: editingExisting ? null : LedgerGlyphs.add,
                primary: true,
                onPressed:
                    _busy ||
                        (!editingExisting &&
                            (state == 'submitted' ||
                                !supported ||
                                statusValue == null))
                    ? null
                    : () => _act(() async {
                        if (editingExisting) {
                          await widgetChannel.invokeMethod<void>('save', {
                            'id': int.parse(_instance!),
                            'config': jsonEncode(config),
                          });
                          return _text('已保存到桌面。', 'Widget saved.');
                        }
                        _requestedPin = true;
                        await widgetChannel.invokeMethod<String>('pin', {
                          'kind': _kind,
                          'config': jsonEncode(config),
                          'data': jsonEncode(snapshot.value ?? {}),
                        });
                        return null;
                      }),
              ),
            ],
          )
        : null;
    return PopScope<void>(
      canPop: !widget.host,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && widget.host) _back();
      },
      child: LedgerScroll(
        heading: PageHeading(title: _name(_kind), onBack: _back),
        footer: footer,
        children: [
          _stage(choice, config, snapshot),
          if (sizes.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: LedgerSpace.sm),
              child: Wrap(
                spacing: LedgerSpace.xs,
                children: [
                  for (final (index, size) in sizes.indexed)
                    _chip(
                      size.label,
                      index == _size,
                      () => setState(() => _size = index),
                    ),
                ],
              ),
            ),
          if (sizes.length > 1)
            Text(
              _text(
                '预览尺寸。桌面上的大小由启动器调整。',
                'Preview sizes. Resize the placed widget from your launcher.',
              ),
              style: LedgerType.label(context.tones.muted),
            ),
          SectionHeading(_text('外观', 'Appearance')),
          _themeStrip(choice, config, snapshot),
          if (_draft['theme'] == 'image') ...[
            _setting(
              _text('背景图片', 'Background photo'),
              _draft['image'] != null
                  ? _text('更换', 'Replace')
                  : _text('选择', 'Choose'),
              _busy ? null : _pickPhoto,
            ),
            if (_draft['image'] != null)
              _setting(
                _text('裁剪图片', 'Crop photo'),
                _cropping ? _text('完成', 'Done') : _text('调整', 'Adjust'),
                () => setState(() {
                  _cropping = !_cropping;
                  if (_cropping) _openSettings = 0;
                }),
              ),
          ],
          SectionHeading(_text('配置', 'Settings')),
          for (final (index, label) in [
            (0, _text('显示与配色', 'Display and color')),
            (1, _text('数据与操作', 'Data and actions')),
          ]) ...[
            _setting(
              label,
              null,
              () => setState(
                () => _openSettings = _openSettings == index ? null : index,
              ),
              open: _openSettings == index,
            ),
            LedgerSection(
              child: _openSettings == index
                  ? _configuration(
                      books,
                      appearance: index == 0,
                      key: ValueKey(index),
                    )
                  : null,
            ),
          ],
          _setting(
            _text('恢复默认配置', 'Restore defaults'),
            null,
            () => setState(() {
              _draft = {};
              _cropping = false;
            }),
          ),
          if (!widget.host)
            Padding(
              padding: const EdgeInsets.only(top: LedgerSpace.sm),
              child: Text(
                _text(
                  '手动添加：长按桌面空白处，打开「小组件」，找到 NG 记账并拖到桌面。',
                  'To add manually, touch and hold the home screen, open Widgets, and drag an NG Accounting widget onto it.',
                ),
                style: LedgerType.label(context.tones.muted),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickPhoto() => _act(() async {
    final picked = await widgetChannel.invokeMethod<String>('pick');
    if (picked != null && mounted) _change('image', picked);
    return null;
  });

  Widget _stage(
    _WidgetSize size,
    WidgetJson config,
    AsyncValue<WidgetJson> data,
  ) => LayoutBuilder(
    builder: (context, bounds) {
      final maxWidth = (bounds.maxWidth - 32).clamp(1.0, 416.0);
      final width = size.w < 200
          ? (size.w * 1.40).clamp(1.0, maxWidth)
          : maxWidth;
      final rendered = data.when(
        loading: () => Center(child: Text(context.strings.pleaseWait)),
        error: (_, _) => Center(child: Text(context.strings.loadFailure)),
        data: (snapshot) => _WidgetPreview(
          kind: _kind,
          size: size,
          config: jsonEncode(config),
          data: jsonEncode(snapshot),
          fill: true,
        ),
      );
      final crop =
          _cropping && _draft['theme'] == 'image' && _draft['image'] != null;
      final height = width * size.h / size.w;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: context.tones.surface,
          borderRadius: LedgerSpace.panel,
          border: Border.all(color: context.tones.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(LedgerSpace.md),
          child: Column(
            children: [
              SizedBox(
                width: width,
                height: height,
                child: crop
                    ? GestureDetector(
                        onScaleStart: (_) {
                          _cropOrigin = Offset(
                            (_draft['cropX'] as int? ?? 50).toDouble(),
                            (_draft['cropY'] as int? ?? 50).toDouble(),
                          );
                          _zoomOrigin = (_draft['zoom'] as int? ?? 100)
                              .toDouble();
                        },
                        onScaleUpdate: (details) => setState(() {
                          _cropOrigin -= Offset(
                            details.focalPointDelta.dx * 120 / width,
                            details.focalPointDelta.dy * 120 / height,
                          );
                          _cropOrigin = Offset(
                            _cropOrigin.dx.clamp(0.0, 100.0),
                            _cropOrigin.dy.clamp(0.0, 100.0),
                          );
                          _draft['cropX'] = _cropOrigin.dx.round();
                          _draft['cropY'] = _cropOrigin.dy.round();
                          _draft['zoom'] = (_zoomOrigin * details.scale)
                              .round()
                              .clamp(100, 300);
                        }),
                        child: rendered,
                      )
                    : rendered,
              ),
              if (crop)
                Padding(
                  padding: const EdgeInsets.only(top: LedgerSpace.xs),
                  child: Text(
                    _text('拖动调整位置，双指缩放', 'Drag to position, pinch to zoom'),
                    style: LedgerType.label(context.tones.muted),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _themeStrip(
    _WidgetSize size,
    WidgetJson config,
    AsyncValue<WidgetJson> data,
  ) {
    final selected = _draft['theme'] as String? ?? 'plain';
    final rendered = data.value;
    return LayoutBuilder(
      builder: (context, bounds) {
        final columns = bounds.maxWidth >= 590
            ? 6
            : bounds.maxWidth >= 282
            ? 3
            : 2;
        final tile =
            (bounds.maxWidth - (columns - 1) * LedgerSpace.xs) / columns;
        return Wrap(
          spacing: LedgerSpace.xs,
          runSpacing: LedgerSpace.xs,
          children: [
            for (final MapEntry(key: key, value: pair) in _themes.entries)
              SizedBox(
                width: tile,
                child: _hit(
                  () {
                    _change('theme', key);
                    if (key != 'image') setState(() => _cropping = false);
                  },
                  label: _label(pair),
                  selected: selected == key,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 4,
                    ),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 56,
                          child: rendered == null
                              ? null
                              : _WidgetPreview(
                                  kind: _kind,
                                  size: size,
                                  config: jsonEncode({...config, 'theme': key}),
                                  data: jsonEncode(rendered),
                                  fill: true,
                                  thumbnail: true,
                                ),
                        ),
                        const SizedBox(height: LedgerSpace.xxs),
                        Text(
                          _label(pair),
                          textAlign: TextAlign.center,
                          style: LedgerType.label(
                            selected == key
                                ? context.tones.ink
                                : context.tones.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _tabs<T>(List<(T, String)> items, T current, ValueChanged<T> change) =>
      Row(
        children: [
          for (final (key, label) in items)
            Expanded(
              child: _hit(
                () => change(key),
                label: label,
                selected: current == key,
                outlined: false,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: key == current
                            ? context.tones.accent
                            : context.tones.line,
                        width: key == current ? 2 : 1,
                      ),
                    ),
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: LedgerType.item(
                      key == current ? context.tones.ink : context.tones.muted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _chip(String label, bool selected, VoidCallback action) => _hit(
    action,
    label: label,
    selected: selected,
    outlined: false,
    child: Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: LedgerSpace.sm),
      decoration: BoxDecoration(
        color: selected ? context.tones.highlight : null,
        borderRadius: LedgerSpace.control,
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          label,
          style: LedgerType.item(
            selected ? context.tones.ink : context.tones.muted,
          ),
        ),
      ),
    ),
  );

  Widget _hit(
    VoidCallback? press, {
    required Widget child,
    required String label,
    bool? selected,
    bool outlined = true,
  }) => Semantics(
    selected: selected,
    label: label,
    button: true,
    onTap: press,
    enabled: press != null,
    excludeSemantics: true,
    child: LedgerPressFeedback(
      enabled: press != null,
      child: prism.PressSurface(
        fill: const Color(0x00000000),
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.control),
        side: outlined && selected != null
            ? BorderSide(
                color: selected ? context.tones.accent : context.tones.line,
              )
            : BorderSide.none,
        padding: EdgeInsets.zero,
        onPressed: press,
        child: child,
      ),
    ),
  );

  Widget _setting(
    String title,
    String? value,
    VoidCallback? action, {
    bool? open,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.tones.line)),
    ),
    child: _hit(
      action,
      label: value == null ? title : '$title · $value',
      outlined: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
          child: Row(
            children: [
              Expanded(
                child: Text(title, style: LedgerType.item(context.tones.ink)),
              ),
              if (value != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: LedgerSpace.xs,
                    ),
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: LedgerType.label(context.tones.muted),
                    ),
                  ),
                ),
              const SizedBox(width: LedgerSpace.xs),
              AnimatedRotation(
                turns: open == true ? .5 : 0,
                duration: LedgerMotion.duration(context, LedgerMotion.quick),
                child: GlyphIcon(
                  open == null ? Glyphs.chevronForward : Glyphs.chevronDown,
                  color: context.tones.muted,
                  size: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  String? _status(String? state) => switch (state) {
    'submitted' => _text(
      '请求已送出，等待桌面确认。没有回执时，可在桌面检查结果。',
      'Request sent. Check the home screen if the launcher sends no confirmation.',
    ),
    'added' => _text(
      '桌面已确认添加。',
      'The launcher confirmed the widget was added.',
    ),
    'unknown' => _text(
      '没有收到确认，结果未知。请检查桌面后再试。',
      'No confirmation was received. Check the home screen before trying again.',
    ),
    'unsupported' => _text(
      '当前桌面不支持应用内添加。',
      'Your launcher requires manual addition.',
    ),
    'rejected' => _text('桌面拒绝了添加请求。', 'The launcher declined the request.'),
    'foreground' => _text(
      '请回到此页后再试。',
      'Bring this page to the foreground and try again.',
    ),
    'failed' => _text('发送添加请求失败。', 'Could not send the add request.'),
    _ => null,
  };

  Widget _configuration(
    List<BookProfile> books, {
    required bool appearance,
    Key? key,
  }) {
    final bookId = _draft['book'] as String?;
    final book = books
        .where((item) => item.book.id == bookId)
        .firstOrNull
        ?.book;
    final codes = books.map((item) => item.book.currency.code).toSet().toList();
    final data = widgetHasData(_kind);
    final supportsPeriod = [
      'trend',
      'assets',
      'categories',
      'recent',
    ].contains(_kind);
    final tint = _draft['tint'] as int?;
    final cfg = <Widget>[
      if (appearance) ...[
        _choice(
          _text('显示模式', 'Display mode'),
          _draft['mode'] as String? ?? 'system',
          [
            ('system', _text('跟随系统', 'System')),
            ('light', _text('浅色', 'Light')),
            ('dark', _text('深色', 'Dark')),
          ],
          (value) => _change('mode', value),
        ),
        _choice(
          _text('自定义配色', 'Accent color'),
          tint?.toString() ?? '',
          [
            ('', _text('主题默认', 'Theme default')),
            for (final (color, label) in [
              (0xff387c62, _text('松绿', 'Pine')),
              (0xff5075a2, _text('雾蓝', 'Blue')),
              (0xff8464a2, _text('淡紫', 'Violet')),
              (0xffaa6553, _text('暖陶', 'Terracotta')),
            ])
              (color.toString(), label),
          ],
          (value) => _change('tint', int.tryParse(value)),
          allowCustom: true,
        ),
        _slider(_text('背景不透明度', 'Background opacity'), 'opacity', 72, 100, 100),
        if (_cropping &&
            _draft['theme'] == 'image' &&
            _draft['image'] != null) ...[
          _slider(_text('裁剪缩放', 'Crop zoom'), 'zoom', 100, 300, 100),
          _slider(_text('裁剪水平位置', 'Horizontal crop'), 'cropX', 0, 100, 50),
          _slider(_text('裁剪垂直位置', 'Vertical crop'), 'cropY', 0, 100, 50),
        ],
      ] else ...[
        _choice(
          _text('关联账本', 'Book'),
          bookId ?? '',
          [
            (
              '',
              _text(
                _kind == 'goal' ? '选择账本' : '全部账本',
                _kind == 'goal' ? 'Choose book' : 'All books',
              ),
            ),
            for (final item in books) (item.book.id, item.book.name),
          ],
          (value) => setState(() {
            if (value.isEmpty) {
              _draft.remove('book');
            } else {
              _draft['book'] = value;
            }
            for (final key in ['currency', 'wallet', 'target', 'budget']) {
              _draft.remove(key);
            }
          }),
        ),
        if (data &&
            bookId == null &&
            codes.length > 1 &&
            _kind != 'goal' &&
            _kind != 'diary')
          _choice(
            _text('汇总币种', 'Reporting currency'),
            _draft['currency'] as String? ??
                (_kind == 'recent' ? '' : codes.first),
            [
              if (_kind == 'recent') ('', _text('所有币种', 'All currencies')),
              for (final code in codes) (code, code),
            ],
            (value) => _change('currency', value.isEmpty ? null : value),
          ),
        if (supportsPeriod)
          _choice(
            _text('统计周期', 'Period'),
            _draft['period'] as String? ?? 'month',
            [
              ('week', _text('本周', 'This week')),
              ('month', _text('本月', 'This month')),
              ('year', _text('今年', 'This year')),
            ],
            (value) => _change('period', value),
          ),
        if (_kind == 'budget' && book != null) _budget(book),
        if (_kind == 'goal' && book != null) ..._goal(book),
        if (data)
          LedgerSwitch(
            _text('隐藏敏感信息', 'Hide private data'),
            value: _draft['hidden'] == true,
            onChanged: (value) => _change('hidden', value),
          ),
        _choice(
          _text('点击卡片', 'Tap card'),
          _draft['tap'] as String? ?? 'default',
          [
            ('default', _text('组件默认', 'Widget default')),
            ('expense', _text('记支出', 'Record expense')),
            ('income', _text('记收入', 'Record income')),
            ('capture', _text('识图记账', 'Scan receipt')),
            ('transfer', _text('转账', 'Transfer')),
            ('manage', _text('管理组件', 'Manage widget')),
            ('none', _text('无操作', 'No action')),
          ],
          (value) => _change('tap', value),
        ),
      ],
    ];
    return Padding(
      key: key,
      padding: const EdgeInsetsDirectional.only(start: LedgerSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: cfg,
      ),
    );
  }

  Widget _budget(Book book) {
    final budgets = ref.watch(budgetsProvider(book.id)).value ?? const [];
    final day = calendarDay(DateTime.now()).start;
    final active = budgets.where(
      (budget) =>
          !day.isBefore(budget.plan.range.start) &&
          day.isBefore(budget.plan.range.end),
    );
    return _choice(_text('预算', 'Budget'), _draft['budget'] as String? ?? '', [
      ('', _text('账本总预算', 'Book-wide budget')),
      for (final budget in active.where((budget) => budget.category != null))
        (budget.plan.id, budget.category!),
    ], (value) => _change('budget', value.isEmpty ? null : value));
  }

  List<Widget> _goal(Book book) {
    final portfolio = ref.watch(portfolioProvider(book.id)).value;
    final accounts =
        portfolio?.balances
            .map((item) => item.wallet)
            .where(
              (item) =>
                  !item.archived && item.account.kind == AccountKind.asset,
            )
            .toList() ??
        const <WalletProfile>[];
    final wallet = accounts
        .where((item) => item.account.id == _draft['wallet'])
        .firstOrNull;
    final currency = wallet?.account.currency;
    final minor = int.tryParse(_draft['target']?.toString() ?? '');
    return [
      _choice(
        _text('储蓄账户', 'Savings account'),
        _draft['wallet'] as String? ?? '',
        [
          ('', _text('选择账户', 'Choose account')),
          for (final item in accounts) (item.account.id, item.account.name),
        ],
        (value) => setState(() {
          _draft['wallet'] = value;
          _draft.remove('target');
        }),
      ),
      LedgerButton(
        label: _draft['goal'] as String? ?? _text('设置目标名称', 'Set goal name'),
        onPressed: () => _input(
          _text('目标名称', 'Goal name'),
          _draft['goal'] as String? ?? '',
          48,
          (value) =>
              _change('goal', value.trim().isEmpty ? null : value.trim()),
        ),
      ),
      if (currency != null)
        LedgerButton(
          label: minor == null
              ? _text('设置目标金额', 'Set target amount')
              : '${_text('目标', 'Target')} · ${Money(currency, minor).toDecimal()} ${currency.code}',
          onPressed: () => _input(
            _text('目标金额', 'Target amount'),
            minor == null ? '' : Money(currency, minor).toDecimal(),
            28,
            (value) {
              final amount = Money.parse(currency, value.trim());
              if (amount.minor <= 0) {
                throw const FormatException('Non-positive target');
              }
              _change('target', amount.minor.toString());
            },
          ),
        ),
      Text(
        _text(
          '使用所选账户的实际余额计算攒钱进度。',
          'Progress uses the linked account’s actual balance.',
        ),
        style: LedgerType.label(context.tones.muted),
      ),
    ];
  }

  Widget _slider(String title, String key, int min, int max, int fallback) {
    final value = _draft[key] as int? ?? fallback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$title · $value%'),
        prism.Slider(
          value: value.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          onChanged: (next) => _change(key, next.round()),
        ),
      ],
    );
  }

  Widget _choice(
    String title,
    String current,
    List<(String, String)> options,
    ValueChanged<String> selected, {
    bool allowCustom = false,
  }) {
    final name = options
        .where((option) => option.$1 == current)
        .firstOrNull
        ?.$2;
    return _setting(
      title,
      name ?? _text('自定义或已失效', 'Custom or unavailable'),
      () async {
        final value = await selectLedgerOption<String>(context, title, [
          ...options,
          if (allowCustom) ('custom', _text('输入十六进制颜色', 'Enter hex color')),
        ], isSelected: (value) => value == current);
        if (value == null || !mounted) return;
        if (value == 'custom') {
          await _input(_text('颜色（RRGGBB）', 'Color (RRGGBB)'), '', 7, (value) {
            final hex = value.trim().replaceFirst('#', '');
            if (!RegExp(r'^[\da-fA-F]{6}$').hasMatch(hex)) {
              throw const FormatException('Invalid color');
            }
            _change('tint', 0xff000000 | int.parse(hex, radix: 16));
          });
        } else {
          selected(value);
        }
      },
    );
  }

  Future<void> _input(
    String title,
    String initial,
    int limit,
    ValueChanged<String> save,
  ) async {
    final result = await askLedgerText(context, title, initial);
    if (result == null || !mounted) return;
    try {
      if (result.length > limit) throw const FormatException('Input too long');
      save(result);
    } on FormatException {
      setState(() => _message = _text('输入格式有误。', 'Check the input format.'));
    } on RangeError {
      setState(() => _message = _text('金额超出范围。', 'Amount is out of range.'));
    }
  }

  Future<void> _act(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final message = await action();
      if (mounted) setState(() => _message = message);
    } on PlatformException {
      if (mounted) {
        setState(
          () => _message = _text(
            '小组件操作失败，请重试。',
            'Widget operation failed. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        ref.invalidate(_instancesProvider);
        ref.invalidate(_statusProvider);
      }
    }
  }
}

class _WidgetPreview extends StatefulWidget {
  const _WidgetPreview({
    required this.kind,
    required this.size,
    required this.config,
    required this.data,
    this.fill = false,
    this.thumbnail = false,
  });
  final String kind;
  final _WidgetSize size;
  final String config;
  final String data;
  final bool fill;
  final bool thumbnail;

  @override
  State<_WidgetPreview> createState() => _WidgetPreviewState();
}

class _WidgetPreviewState extends State<_WidgetPreview> {
  Timer? _debounce;
  Uint8List? _image;
  bool _error = false;
  int _request = 0;
  late String _language;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _language = context.strings.localeName.startsWith('zh') ? 'zh' : 'en';
    _image = null;
    _render();
  }

  @override
  void didUpdateWidget(_WidgetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thumbnail != widget.thumbnail ||
        oldWidget.size != widget.size ||
        oldWidget.kind != widget.kind ||
        oldWidget.config != widget.config ||
        oldWidget.data != widget.data) {
      final oldPrivacy = (jsonDecode(oldWidget.config) as WidgetJson)['hidden'];
      final privacy = (jsonDecode(widget.config) as WidgetJson)['hidden'];
      if (oldWidget.kind != widget.kind ||
          oldWidget.size != widget.size ||
          oldPrivacy != privacy ||
          oldWidget.data != widget.data) {
        _image = null;
      }
      _render();
    }
  }

  void _render() {
    final request = ++_request;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 100), () async {
      try {
        final result = await widgetChannel.invokeMethod<Uint8List>('preview', {
          'kind': widget.kind,
          'width': widget.size.w,
          'height': widget.size.h,
          'language': _language,
          'config': widget.config,
          'data': widget.data,
          'thumbnail': widget.thumbnail,
        });
        if (mounted && request == _request) {
          setState(() {
            _image = result;
            _error = result == null;
          });
        }
      } catch (_) {
        if (mounted && request == _request) setState(() => _error = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(
      width: widget.fill ? null : widget.size.w.toDouble(),
      child: AspectRatio(
        aspectRatio: widget.size.w / widget.size.h,
        child:
            (AmountPrivacy.hides(context) && widgetHasData(widget.kind)) ||
                _image == null
            ? Center(
                child: Text(
                  AmountPrivacy.hides(context) && widgetHasData(widget.kind)
                      ? (context.strings.localeName.startsWith('zh')
                            ? '已隐藏敏感信息'
                            : 'Private data hidden')
                      : _error
                      ? context.strings.loadFailure
                      : context.strings.pleaseWait,
                ),
              )
            : Semantics(
                label: _language == 'zh'
                    ? _names[widget.kind]!.$1
                    : _names[widget.kind]!.$2,
                image: true,
                child: Image.memory(
                  _image!,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
      ),
    ),
  );

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}
