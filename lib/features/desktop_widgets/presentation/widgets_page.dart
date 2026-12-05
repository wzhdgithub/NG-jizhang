import 'dart:async';
import 'dart:convert';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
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
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

class WidgetsPage extends ConsumerStatefulWidget {
  const WidgetsPage({super.key, this.initialId, this.host = false});
  final int? initialId;
  final bool host;

  @override
  ConsumerState<WidgetsPage> createState() => _WidgetsPageState();
}

class _WidgetsPageState extends ConsumerState<WidgetsPage> {
  String _kind = 'today';
  WidgetJson _draft = {};
  String? _instance;
  int _category = 0;
  int _size = 0;
  bool _open = false;
  bool _busy = false;
  bool _appliedInitial = false;
  String? _message;

  bool get _zh => context.strings.localeName.startsWith('zh');
  String _text(String zh, String en) => _zh ? zh : en;
  String _name(String key) => _label(_names[key]!);
  String _label((String, String) pair) => _zh ? pair.$1 : pair.$2;

  void _select(String kind, {String? id, WidgetJson? config}) {
    setState(() {
      _kind = kind;
      _size = 0;
      _instance = id;
      _draft = {...?config};
      _message = null;
      _category = _groups.indexWhere((group) => group.contains(kind));
    });
  }

  void _change(String key, Object? value) => setState(() {
    if (value == null) {
      _draft.remove(key);
    } else {
      _draft[key] = value;
    }
    _message = null;
  });

  @override
  Widget build(BuildContext context) {
    final instances = ref.watch(_instancesProvider);
    final status = ref.watch(_statusProvider);
    final statusValue = status.value;
    final books =
        ref.watch(bookProfilesProvider).value ?? const <BookProfile>[];
    if (!_appliedInitial && instances.hasValue) {
      _appliedInitial = true;
      final id = widget.initialId?.toString();
      final config = instances.value?[id];
      if (id != null && config != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _select(config['kind'] as String, id: id, config: config);
          setState(() => _open = true);
        });
      }
    }
    final choice = _sizes(_kind)[_size];
    final config = {..._draft, 'kind': _kind};
    final scope = <String, Object?>{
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
    final snapshot = ref.watch(
      _previewData((config: jsonEncode(scope), language: _zh ? 'zh' : 'en')),
    );
    final state = statusValue?['state'] as String?;
    return PopScope<void>(
      canPop: !widget.host,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && widget.host) {
          unawaited(widgetChannel.invokeMethod<void>('closeConfiguration'));
        }
      },
      child: LedgerScroll(
        heading: PageHeading(
          title: _text('桌面小组件', 'Home screen widgets'),
          onBack: () {
            if (widget.host) {
              unawaited(widgetChannel.invokeMethod<void>('closeConfiguration'));
            } else {
              ledgerBack(context);
            }
          },
        ),
        children: [
          if (!widget.host) ...[
            _choices(
              [
                (0, _text('概览', 'Overview')),
                (1, _text('分析', 'Insights')),
                (2, _text('快记', 'Shortcuts')),
              ],
              _category,
              (value) => _select(_groups[value].first),
            ),
            const SizedBox(height: LedgerSpace.xs),
            LedgerMotionSwap(
              child: KeyedSubtree(
                key: ValueKey(_category),
                child: _choices(
                  [for (final key in _groups[_category]) (key, _name(key))],
                  _kind,
                  (key) => _select(key),
                ),
              ),
            ),
          ],
          SectionHeading(_name(_kind)),
          LedgerPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _choices(
                  [
                    for (final (index, option) in _sizes(_kind).indexed)
                      (index, option.label),
                  ],
                  _size,
                  (value) => setState(() => _size = value),
                ),
                const SizedBox(height: LedgerSpace.sm),
                snapshot.when(
                  loading: () =>
                      Center(child: Text(context.strings.pleaseWait)),
                  error: (_, _) =>
                      Center(child: Text(context.strings.loadFailure)),
                  data: (data) => _WidgetPreview(
                    kind: _kind,
                    size: choice,
                    config: jsonEncode(config),
                    data: jsonEncode(data),
                  ),
                ),
                const SizedBox(height: LedgerSpace.sm),
                _choices(
                  [
                    for (final entry in _themes.entries)
                      (entry.key, _label(entry.value)),
                  ],
                  _draft['theme'] as String? ?? 'plain',
                  (value) {
                    _change('theme', value);
                    if (value == 'image') setState(() => _open = true);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: LedgerSpace.sm),
          LedgerButton(
            label: _open
                ? _text('收起配置', 'Hide settings')
                : _text('个性化配置', 'Customize'),
            onPressed: () => setState(() => _open = !_open),
          ),
          LedgerMotionSwap(
            child: _open
                ? _configuration(books, key: const ValueKey('configuration'))
                : const SizedBox.shrink(key: ValueKey('closed')),
          ),
          const SizedBox(height: LedgerSpace.sm),
          LedgerStatus(
            _message ??
                (widget.host
                    ? null
                    : _status(
                        statusValue?['supported'] == false
                            ? 'unsupported'
                            : state,
                      )),
          ),
          if (_instance != null)
            LedgerButton(
              label: _text('保存到小组件', 'Save widget'),
              primary: true,
              onPressed: _busy
                  ? null
                  : () => _act(() async {
                      await widgetChannel.invokeMethod<void>('save', {
                        'id': int.parse(_instance!),
                        'config': jsonEncode(config),
                      });
                      return _text('已保存', 'Widget saved');
                    }),
            )
          else if (!widget.host)
            LedgerButton(
              label: _text('添加到桌面', 'Add to home screen'),
              primary: true,
              onPressed:
                  _busy ||
                      state == 'submitted' ||
                      statusValue?['supported'] == false
                  ? null
                  : () => _act(() async {
                      await widgetChannel.invokeMethod<String>('pin', {
                        'kind': _kind,
                        'config': jsonEncode(config),
                        'data': jsonEncode(snapshot.value ?? {}),
                      });
                      return null;
                    }),
            ),
          if (!widget.host && (state == 'submitted' || state == 'unknown'))
            LedgerButton(
              label: _text('未添加？结束等待', 'Still missing? End waiting'),
              onPressed: _busy
                  ? null
                  : () => _act(() async {
                      await widgetChannel.invokeMethod<String>('check');
                      return null;
                    }),
            ),
          if (!widget.host) ...[
            const SizedBox(height: LedgerSpace.xs),
            Text(
              _text(
                '也可以长按桌面空白处，打开「小组件」，找到 NG 记账并拖到桌面。添加后可在这里配置。',
                'You can also touch and hold an empty area on the home screen, open Widgets, and drag an NG Accounting widget onto it. Configure it here after adding.',
              ),
              style: LedgerType.label(context.tones.muted),
            ),
            if (instances.value?.isNotEmpty == true) ...[
              SectionHeading(_text('桌面上的小组件', 'Widgets on your home screen')),
              LedgerPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final MapEntry(key: id, value: saved)
                        in instances.value!.entries)
                      LedgerButton(
                        label: '${_name(saved['kind'] as String)} · $id',
                        onPressed: () {
                          _select(
                            saved['kind'] as String,
                            id: id,
                            config: saved,
                          );
                          setState(() => _open = true);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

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

  Widget _configuration(List<BookProfile> books, {Key? key}) {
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
      if (_draft['theme'] == 'image') ...[
        LedgerButton(
          label: _text('选取背景图片', 'Choose background photo'),
          onPressed: _busy
              ? null
              : () => _act(() async {
                  final picked = await widgetChannel.invokeMethod<String>(
                    'pick',
                  );
                  if (picked != null && mounted) _change('image', picked);
                  return null;
                }),
        ),
        if (_draft['image'] != null) ...[
          _slider(_text('裁剪缩放', 'Crop zoom'), 'zoom', 100, 300, 100),
          _slider(_text('裁剪水平位置', 'Horizontal crop'), 'cropX', 0, 100, 50),
          _slider(_text('裁剪垂直位置', 'Vertical crop'), 'cropY', 0, 100, 50),
        ],
      ],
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
      LedgerButton(
        label: _text('恢复默认配置', 'Restore defaults'),
        onPressed: () => setState(() => _draft = {}),
      ),
    ];
    return LedgerPanel(
      key: key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, control) in cfg.indexed) ...[
            if (index > 0) const SizedBox(height: LedgerSpace.xs),
            control,
          ],
        ],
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
    return LedgerButton(
      label: '$title · ${name ?? _text('自定义或已失效', 'Custom or unavailable')}',
      onPressed: () async {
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

  Widget _choices<T>(
    List<(T, String)> options,
    T selected,
    ValueChanged<T> changed,
  ) => Wrap(
    spacing: LedgerSpace.xs,
    runSpacing: LedgerSpace.xs,
    children: [
      for (final option in options)
        LedgerButton(
          label: option.$2,
          primary: selected == option.$1,
          onPressed: () => changed(option.$1),
        ),
    ],
  );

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
  });
  final String kind;
  final _WidgetSize size;
  final String config;
  final String data;

  @override
  State<_WidgetPreview> createState() => _WidgetPreviewState();
}

class _WidgetPreviewState extends State<_WidgetPreview> {
  Timer? _debounce;
  Uint8List? _image;
  bool _error = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  @override
  void didUpdateWidget(_WidgetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.size != widget.size ||
        oldWidget.kind != widget.kind ||
        oldWidget.config != widget.config ||
        oldWidget.data != widget.data) {
      final oldPrivacy = (jsonDecode(oldWidget.config) as WidgetJson)['hidden'];
      final privacy = (jsonDecode(widget.config) as WidgetJson)['hidden'];
      if (oldWidget.kind != widget.kind ||
          oldWidget.size != widget.size ||
          oldPrivacy != privacy) {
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
          'config': widget.config,
          'data': widget.data,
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
      width: widget.size.w.toDouble(),
      child: AspectRatio(
        aspectRatio: widget.size.w / widget.size.h,
        child: _image == null
            ? Center(
                child: Text(
                  _error
                      ? context.strings.loadFailure
                      : context.strings.pleaseWait,
                ),
              )
            : Semantics(
                label: context.strings.desktopTitle,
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
