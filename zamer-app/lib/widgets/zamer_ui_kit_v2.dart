import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../design_system/zamer_tokens.dart';

/// Native translation of ZAMER UI Kit 1.2: contextual radial dial v2.
/// The CAD model and all editing operations remain in the production screens.
/// This widget is presentation plus a typed command dispatcher, not a fake
/// second drawing surface.
abstract final class ZamerKitColors {
  static const canvas = ZamerColors.surfaceLow;
  static const bg = ZamerColors.background;
  static const panel = ZamerColors.surface;
  static const raised = ZamerColors.surfaceHighest;
  static const line = ZamerColors.outlineLight;
  static const text = ZamerColors.textPrimary;
  static const muted = ZamerColors.textMuted;
  static const peach = ZamerColors.accent;
  static const peachDim = Color(0xFFB58F68);
  static const ink = ZamerColors.accentInk;
}

class ZamerKitCommand {
  const ZamerKitCommand(this.id, this.label, this.icon, {this.enabled = true});
  final String id;
  final String label;
  final IconData icon;
  final bool enabled;
}

/// Controls only the real four domains. Object navigation has ONE category:
/// "Мебель". Kitchen, decor and sanitary models are catalog entries, not
/// separate pages/categories within the furniture window.
abstract final class ZamerKitNavigation {
  static const domains = <String>['План', 'Пол', 'Объекты', 'Электрика'];

  static List<String> categories(int domain) => switch (domain) {
    0 => const ['Стены', 'Перегородки', 'Проёмы', 'Демонтаж', 'Размеры'],
    1 => const ['Покрытия', 'Подложка', 'Плинтус'],
    2 => const ['Мебель'],
    _ => const ['Розетки', 'Выключатели', 'Свет', 'Линии', 'Щит', 'Группы'],
  };
}

/// Fixed primary slot placement is part of the accepted interaction contract.
class ZamerKitFan extends StatefulWidget {
  const ZamerKitFan({
    super.key,
    required this.contextId,
    required this.first,
    required this.second,
    required this.outer,
    required this.onCommand,
    this.selectedCommand = 'select',
  });

  final String contextId;
  final ZamerKitCommand first, second;
  final List<ZamerKitCommand> outer;
  final String selectedCommand;
  final ValueChanged<String> onCommand;

  @override
  State<ZamerKitFan> createState() => _ZamerKitFanState();
}

class _ZamerKitFanState extends State<ZamerKitFan> {
  // Keep construction canvas accessible until the dial is explicitly opened.
  bool _expanded = false;
  bool _leftHanded = false;
  int _ringOffset = 0;
  double _dragAmount = 0;
  bool _ringWasDragged = false;
  bool _draggingOuter = false;
  double? _lastOuterAngle;

  static const _select = ZamerKitCommand(
    'select', 'Выбрать', Icons.near_me_outlined);
  static const _size = 244.0;
  static const _center = Offset(188, 188);

  @override
  void didUpdateWidget(covariant ZamerKitFan oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contextId != widget.contextId) _ringOffset = 0;
  }

  Offset _point(double radius, double angle) {
    final rad = angle * math.pi / 180;
    final x = _center.dx + radius * math.cos(rad);
    return Offset(_leftHanded ? _size - x : x,
        _center.dy + radius * math.sin(rad));
  }

  Widget _label(ZamerKitCommand command, Offset pos, {
    required bool outer,
  }) {
    final active = command.id == widget.selectedCommand;
    final foreground = !command.enabled
        ? ZamerKitColors.muted.withValues(alpha: .48)
        : active ? ZamerKitColors.peach : ZamerKitColors.text;
    final w = outer ? 64.0 : 50.0;
    return Positioned(
      left: pos.dx - w / 2,
      top: pos.dy - 30,
      child: IgnorePointer(
        child: SizedBox(
          width: w,
          height: 60,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(command.icon, size: outer ? 18 : 17, color: foreground),
              const SizedBox(height: 2),
              Text(command.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: foreground,
                  fontSize: outer ? 9.5 : 8.5,
                  height: 1.08,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _angleFor(Offset local) {
    final p = _leftHanded
        ? Offset(_size - local.dx, local.dy) : local;
    final v = p - _center;
    return math.atan2(v.dy, v.dx) * 180 / math.pi;
  }

  List<ZamerKitCommand> get _visibleRingCommands =>
      widget.outer.where((command) => command.enabled).toList(growable: false);

  int get _lastRingStart => math.max(0, _visibleRingCommands.length - 3);

  void _stepRing(int direction) {
    if (_visibleRingCommands.length <= 3) return;
    setState(() {
      _ringOffset = (_ringOffset + direction).clamp(0, _lastRingStart);
    });
  }

  void _tap(TapUpDetails e) {
    final raw = e.localPosition;
    final p = _leftHanded ? Offset(_size - raw.dx, raw.dy) : raw;
    final v = p - _center;
    final r = v.distance;

    if (r <= 31) {
      setState(() => _expanded = !_expanded);
      return;
    }
    if (_ringWasDragged) {
      _ringWasDragged = false;
      return;
    }
    if (!_expanded) return;
    final primary = <ZamerKitCommand>[_select, widget.first, widget.second];
    for (var i = 0; i < primary.length; i++) {
      if ((raw - _point(76, [180.0, 225.0, 270.0][i])).distance <= 27 &&
          primary[i].enabled) {
        widget.onCommand(primary[i].id);
        return;
      }
    }
    for (var i = 0; i < 3 && _ringOffset + i < _visibleRingCommands.length; i++) {
      if ((raw - _point(146, [180.0, 220.0, 260.0][i])).distance <= 34) {
        widget.onCommand(_visibleRingCommands[_ringOffset + i].id);
        return;
      }
    }
  }

  void _showAll() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ZamerKitColors.panel,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .72),
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('Команды веера',
                  style: TextStyle(color: ZamerKitColors.text,
                    fontWeight: FontWeight.w700)),
                subtitle: Text('Недоступные действия пока не подключены',
                  style: TextStyle(color: ZamerKitColors.muted)),
              ),
              for (final cmd in [_select, widget.first, widget.second,
                ...widget.outer])
                ListTile(
                  key: ValueKey('fan-command-${cmd.id}'),
                  enabled: cmd.enabled,
                  leading: Icon(cmd.icon,
                    color: cmd.enabled
                      ? ZamerKitColors.peach : ZamerKitColors.muted),
                  title: Text(cmd.label),
                  trailing: !cmd.enabled
                    ? const Icon(Icons.lock_outline_rounded, size: 18)
                    : null,
                  onTap: !cmd.enabled ? null : () {
                    Navigator.pop(ctx);
                    widget.onCommand(cmd.id);
                  },
                ),
              SwitchListTile.adaptive(
                title: const Text('Для левой руки'),
                value: _leftHanded,
                onChanged: (value) {
                  setState(() => _leftHanded = value);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final collapsedCenter = _leftHanded
        ? Offset(_size - _center.dx, _center.dy) : _center;
    final items = <ZamerKitCommand>[];
    for (var i = _ringOffset;
        i < math.min(_ringOffset + 3, _visibleRingCommands.length); i++) {
      items.add(_visibleRingCommands[i]);
    }
    if (!_expanded) {
      // Fixed 208x208 coordinate space for both states. The peach centre
      // never jumps when opened; only the two actual child hit rectangles
      // receive gestures, leaving the rest of this area to the CAD canvas.
      return SizedBox(
        width: _size, height: _size,
        child: Stack(children: [
          Positioned(
            left: _leftHanded ? collapsedCenter.dx + 32 : collapsedCenter.dx - 128,
            top: collapsedCenter.dy - 25,
            child: Material(
              color: ZamerKitColors.panel,
              elevation: 4,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: const ValueKey('fan-quick-select'),
                onTap: () => widget.onCommand('select'),
                borderRadius: BorderRadius.circular(14),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.near_me_outlined, size: 17,
                      color: ZamerKitColors.peach),
                    SizedBox(width: 5),
                    Text('Выбрать', style: TextStyle(
                      color: ZamerKitColors.text, fontSize: 11,
                      fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          ),
          Positioned(
            left: collapsedCenter.dx - 28, top: collapsedCenter.dy - 28,
            child: InkWell(
              key: const ValueKey('fan-expand'),
              onTap: () => setState(() => _expanded = true),
              onLongPress: _showAll,
              customBorder: const CircleBorder(),
              child: Container(
                width: 56, height: 56,
                decoration: BoxDecoration(
                  color: ZamerKitColors.peach,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(
                    color: ZamerKitColors.peach.withValues(alpha: .22),
                    blurRadius: 18)],
                ),
                child: const Icon(Icons.tune_rounded,
                  color: ZamerKitColors.ink, size: 24),
              ),
            ),
          ),
        ]),
      );
    }

    return SizedBox(
      width: _size, height: _size,
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onTapUp: _tap,
        onLongPress: _showAll,
        onPanStart: (details) {
          final local = details.localPosition;
          final p = _leftHanded
              ? Offset(_size - local.dx, local.dy) : local;
          final distance = (p - _center).distance;
          _draggingOuter = _expanded &&
              distance >= 112 && distance <= 180;
          _lastOuterAngle = _draggingOuter
              ? _angleFor(local) : null;
          _dragAmount = 0;
          _ringWasDragged = false;
        },
        onPanUpdate: (d) {
          if (!_draggingOuter || _lastOuterAngle == null) return;
          final angle = _angleFor(d.localPosition);
          var delta = angle - _lastOuterAngle!;
          if (delta > 180) delta -= 360;
          if (delta < -180) delta += 360;
          _dragAmount += delta;
          _lastOuterAngle = angle;
          if (_dragAmount.abs() >= 18) {
            _ringWasDragged = true;
            _stepRing(_dragAmount < 0 ? 1 : -1);
            _dragAmount = 0;
          }
        },
        onPanEnd: (_) {
          // Flutter's pan recognizer has already defeated the tap recognizer.
          // Clear the gesture guard so the *next* genuine tap still works.
          _draggingOuter = false;
          _lastOuterAngle = null;
          _ringWasDragged = false;
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedSwitcher(
              duration: Duration(milliseconds: _expanded ? 380 : 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: CustomPaint(
                key: ValueKey(_expanded),
                size: const Size(_size, _size),
                painter: _FanShellPainter(
                  leftHanded: _leftHanded,
                  showMain: _expanded,
                  showOuter: _expanded ? items.length : 0,
                  selected: widget.selectedCommand,
                  firstId: widget.first.id,
                  secondId: widget.second.id,
                ),
              ),
            ),
            if (_expanded) ...[
              _label(_select, _point(76, 180), outer: false),
              _label(widget.first, _point(76, 225), outer: false),
              _label(widget.second, _point(76, 270), outer: false),
              for (var i = 0; i < items.length; i++)
                _label(items[i],
                  _point(146, [180.0, 220.0, 260.0][i]), outer: true),
            ] else
              _label(_select, _point(76, 180), outer: false),
            Positioned(
              left: _point(0, 0).dx - 28,
              top: 160,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                width: 56, height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color(0xFFF7D8B0), Color(0xFFE3C5A2),
                      Color(0xFFD9B48C)],
                  ),
                  border: Border.all(color: const Color(0xFFFBE4CA)),
                  boxShadow: [
                    BoxShadow(color: ZamerKitColors.peach.withValues(alpha:.36),
                      blurRadius: 24, spreadRadius: 1),
                    const BoxShadow(color: Colors.black45,
                      blurRadius: 14, offset: Offset(0, 6)),
                  ],
                ),
                child: Icon(_expanded ? Icons.close_rounded
                    : Icons.tune_rounded,
                  color: ZamerKitColors.ink, size: 27),
              ),
            ),
            Positioned(
              top: 1,
              left: _leftHanded ? 165 : 8,
              child: _expanded && _visibleRingCommands.length > 3
                ? GestureDetector(
                  onTap: _showAll,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ZamerKitColors.panel,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: ZamerKitColors.line)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 3),
                      child: Text(
                        '${_ringOffset + 1}–${math.min(_ringOffset + 3,
                          _visibleRingCommands.length)}/${_visibleRingCommands.length}',
                        style: const TextStyle(color: ZamerKitColors.muted,
                          fontSize: 10),
                      ),
                    ),
                  ),
                ) : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _FanShellPainter extends CustomPainter {
  const _FanShellPainter({
    required this.leftHanded,
    required this.showMain,
    required this.showOuter,
    required this.selected,
    required this.firstId,
    required this.secondId,
  });
  final bool leftHanded, showMain;
  final int showOuter;
  final String selected, firstId, secondId;

  Offset _polar(double radius, double degrees) {
    final a = degrees * math.pi / 180;
    final x = 188 + radius * math.cos(a);
    return Offset(leftHanded ? 244 - x : x,
      188 + radius * math.sin(a));
  }

  void _disk(Canvas canvas, Offset center, double radius, bool hot) {
    final path = Path()..addOval(Rect.fromCircle(center: center, radius: radius));
    canvas.drawShadow(path, Colors.black54, 4, false);
    canvas.drawPath(path, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: hot
          ? const [Color(0xFF65513C), Color(0xFF362C23)]
          : const [Color(0xFF44392F), Color(0xFF28231F)],
      ).createShader(path.getBounds()));
    canvas.drawPath(path, Paint()
      ..color = hot ? ZamerKitColors.peach : ZamerKitColors.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = hot ? 1.4 : .7);
  }

  void _arc(Canvas canvas, double radius, double start, double end) {
    final path = Path();
    for (var a = start; a <= end; a += 2) {
      final p = _polar(radius, a);
      if (a == start) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(path, Paint()
      ..color = ZamerKitColors.peach.withValues(alpha: .24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (showMain) {
      _arc(canvas, 76, 180, 270);
      if (showOuter > 1) _arc(canvas, 146, 180, 180 + 40.0 * (showOuter - 1));
    }
    _disk(canvas, _polar(76, 180), 27, selected == 'select');
    if (showMain) {
      _disk(canvas, _polar(76, 225), 27, selected == firstId);
      _disk(canvas, _polar(76, 270), 27, selected == secondId);
    }
    for (var i = 0; i < showOuter; i++) {
      _disk(canvas, _polar(146, 180 + i * 40.0), 34, false);
    }
  }

  @override
  bool? hitTest(Offset position) {
    if ((position - _polar(0, 0)).distance <= 31) return true;
    if ((position - _polar(76, 180)).distance <= 27) return true;
    if (!showMain) return false;
    for (final angle in [225.0, 270.0]) {
      if ((position - _polar(76, angle)).distance <= 27) return true;
    }
    for (var i = 0; i < showOuter; i++) {
      if ((position - _polar(146, 180 + i * 40.0)).distance <= 34) return true;
    }
    return false;
  }

  @override
  bool shouldRepaint(covariant _FanShellPainter old) =>
    leftHanded != old.leftHanded ||
    showMain != old.showMain ||
    showOuter != old.showOuter ||
    selected != old.selected ||
    firstId != old.firstId ||
    secondId != old.secondId;
}

/// The warm Cashmere surface system. Native
/// gradients, not raster screenshots, so taps remain accessible.
class ZamerKitSegment extends StatelessWidget {
  const ZamerKitSegment({
    super.key, required this.label, required this.icon,
    required this.selected, required this.onTap,
    this.stacked = false,
    this.fitLabel = false,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  /// Compact icon-over-label mode for five main Measure destinations.
  final bool stacked;
  final bool fitLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final compact = limits.maxWidth < 108 || fitLabel;
      final textOnly = fitLabel && (limits.maxWidth < 94 ||
          MediaQuery.textScalerOf(context).scale(11) > 12);
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            padding: EdgeInsets.symmetric(
              horizontal: stacked || compact ? 4 : 12,
              vertical: stacked ? 4 : 7),
            constraints: BoxConstraints(minHeight: stacked ? 46 : 40),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: selected
                  ? const [Color(0xFFF7D8B0), Color(0xFFEDCEAA),
                      Color(0xFFE3C5A2), Color(0xFFD9B48C)]
                  : const [Color(0xFF65574A), Color(0xFF40362D),
                      Color(0xFF28231F), Color(0xFF44392F)],
                stops: const [0, .18, .75, 1],
              ),
              border: Border.all(color: selected
                  ? ZamerKitColors.peach : ZamerKitColors.line),
              boxShadow: selected ? [BoxShadow(
                color: ZamerKitColors.peach.withValues(alpha:.18),
                blurRadius: 18)] : null,
            ),
            child: stacked ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: selected
                  ? ZamerKitColors.ink : ZamerKitColors.peach),
                const SizedBox(height: 2),
                Flexible(child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: selected
                    ? ZamerKitColors.ink : ZamerKitColors.text,
                    fontSize: 10, fontWeight: selected
                      ? FontWeight.w700 : FontWeight.w600)))),
              ],
            ) : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!textOnly) ...[
                  Icon(icon, size: compact ? 16 : 19, color: selected
                      ? ZamerKitColors.ink : ZamerKitColors.peach),
                  SizedBox(width: compact ? 3 : 7),
                ],
                Flexible(
                  child: Text(label, maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: selected
                      ? ZamerKitColors.ink : ZamerKitColors.text,
                      fontSize: fitLabel ? 11 : compact ? 10 : 12, fontWeight: selected
                        ? FontWeight.w700 : FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
