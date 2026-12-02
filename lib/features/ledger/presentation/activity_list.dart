import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';

/// A lazy ledger page with bounded animations for live inserts and removals.
class ActivityList<T> extends StatefulWidget {
  const ActivityList({
    super.key,
    required this.items,
    required this.identity,
    required this.row,
    this.pageDirection = 0,
  });

  final List<T> items;
  final Object Function(T) identity;
  final Widget Function(BuildContext, int, T) row;
  final int pageDirection;

  @override
  State<ActivityList<T>> createState() => _ActivityListState<T>();
}

class _ActivityListState<T> extends State<ActivityList<T>>
    with SingleTickerProviderStateMixin {
  static const _changeLimit = 8;
  var _list = GlobalKey<SliverAnimatedListState>();
  late final _arrival = AnimationController(vsync: this);
  bool? _hidden;
  Duration? _duration;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hidden = AmountPrivacy.hides(context);
    final duration = LedgerMotion.duration(context, LedgerMotion.standard);
    if (_hidden != hidden || _duration != duration) {
      if (_duration != null) _list = GlobalKey<SliverAnimatedListState>();
      _arrival.duration = duration;
      if (_duration == null && duration > Duration.zero) {
        _arrival.forward();
      } else {
        _arrival.value = 1;
      }
      _hidden = hidden;
      _duration = duration;
    }
  }

  @override
  void didUpdateWidget(covariant ActivityList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final list = _list.currentState;
    if (list == null) return;
    final before = oldWidget.items;
    final after = widget.items;
    final previous = before.map(oldWidget.identity).toList();
    final next = after.map(widget.identity).toList();
    final previousSet = previous.toSet();
    final nextSet = next.toSet();
    final removed = [
      for (final (index, id) in previous.indexed)
        if (!nextSet.contains(id)) index,
    ];
    final inserted = [
      for (final (index, id) in next.indexed)
        if (!previousSet.contains(id)) index,
    ];
    final time = _duration!;
    if (removed.length + inserted.length > _changeLimit ||
        (time == Duration.zero &&
            (removed.isNotEmpty || inserted.isNotEmpty))) {
      _list = GlobalKey<SliverAnimatedListState>();
      if (time > Duration.zero) _arrival.forward(from: 0);
      return;
    }
    for (final index in removed.reversed) {
      list.removeItem(index, (context, position) {
        return ExcludeFocus(
          child: ExcludeSemantics(
            child: HeroMode(
              enabled: false,
              child: IgnorePointer(
                child: _size(
                  position,
                  oldWidget.row(context, index, before[index]),
                ),
              ),
            ),
          ),
        );
      }, duration: time);
    }
    for (final index in inserted) {
      list.insertItem(index, duration: time);
    }
    if (!_sameOrder(
          previous.where(nextSet.contains),
          next.where(previousSet.contains),
        ) &&
        time > Duration.zero) {
      _arrival.forward(from: 0);
    }
  }

  bool _sameOrder(Iterable<Object> a, Iterable<Object> b) {
    final second = b.iterator;
    for (final key in a) {
      if (!second.moveNext() || key != second.current) return false;
    }
    return !second.moveNext();
  }

  Widget _size(Animation<double> position, Widget child) => SizeTransition(
    sizeFactor: position.drive(CurveTween(curve: LedgerMotion.enter)),
    alignment: Alignment.topCenter,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final indexes = {
      for (final (index, item) in widget.items.indexed)
        ValueKey(widget.identity(item)): index,
    };
    return SliverAnimatedList(
      key: _list,
      initialItemCount: widget.items.length,
      findChildIndexCallback: (key) => indexes[key],
      itemBuilder: (context, index, position) {
        final item = widget.items[index];
        Widget child = widget.row(context, index, item);
        if (index < _changeLimit && _arrival.isAnimating) {
          final offset = widget.pageDirection == 0
              ? const Offset(0, .09)
              : Offset(.10 * widget.pageDirection, 0);
          child = SlideTransition(
            position: _arrival
                .drive(CurveTween(curve: LedgerMotion.enter))
                .drive(Tween(begin: offset, end: Offset.zero)),
            transformHitTests: false,
            child: child,
          );
        }
        return KeyedSubtree(
          key: ValueKey(widget.identity(item)),
          child: position.status == AnimationStatus.completed
              ? child
              : _size(position, child),
        );
      },
    );
  }

  @override
  void dispose() {
    _arrival.dispose();
    super.dispose();
  }
}
