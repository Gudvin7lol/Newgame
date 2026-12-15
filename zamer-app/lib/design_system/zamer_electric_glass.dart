import 'package:flutter/material.dart';
import 'zamer_tokens.dart';

/// Presentation component. Command ownership stays with the application.
class ZamerGlassSurface extends StatelessWidget {
  const ZamerGlassSurface({
    super.key,
    required this.child,
    this.selected = false,
    this.primary = false,
    this.pressed = false,
    this.radius = 16,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final bool selected;
  final bool primary;
  final bool pressed;
  final double radius;
  final EdgeInsetsGeometry padding;

  static const peach = ZamerColors.accent;
  static const surface = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [ZamerColors.surfaceHigh, ZamerColors.surface],
  );
  static const accent = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [ZamerColors.cream, ZamerColors.accent],
  );
  static const inset = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [ZamerColors.surfaceLow, ZamerColors.surface],
  );
  static const edge = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [ZamerColors.outlineLight, ZamerColors.outline],
  );

  @override
  Widget build(BuildContext context) {
    final borderWidth = selected ? 1.5 : 1.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? peach : null,
        gradient: selected ? null : edge,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: pressed ? const [] : const [
          BoxShadow(color: Color(0x50000000), blurRadius: 12, offset: Offset(0, 5)),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(borderWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: pressed ? inset : (primary ? accent : surface),
            borderRadius: BorderRadius.circular(radius - borderWidth),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

enum ZamerElectricKind { socket, switchPoint, light, tv, internet, board, box, cableOutlet }
enum ZamerElectricIconState { plan, fan, selected, disabled }

/// Raster fallback with no external SVG rendering dependency.
/// Wrap interactive instances in a control with a minimum 48 dp hit target.
class ZamerElectricIcon extends StatelessWidget {
  const ZamerElectricIcon({
    super.key,
    required this.kind,
    this.state = ZamerElectricIconState.plan,
    this.size = 28,
    this.assetRoot = 'assets/electric/icons',
  });
  final ZamerElectricKind kind;
  final ZamerElectricIconState state;
  final double size;
  final String assetRoot;

  static const names = {
    ZamerElectricKind.socket: ('socket', 'Розетка'),
    ZamerElectricKind.switchPoint: ('switch', 'Выключатель'),
    ZamerElectricKind.light: ('light', 'Светильник'),
    ZamerElectricKind.tv: ('tv', 'ТВ'),
    ZamerElectricKind.internet: ('net', 'Интернет'),
    ZamerElectricKind.board: ('board', 'Щит'),
    ZamerElectricKind.box: ('box', 'Распределительная коробка'),
    ZamerElectricKind.cableOutlet: ('outlet', 'Вывод кабеля'),
  };

  @override
  Widget build(BuildContext context) {
    final entry = names[kind]!;
    return Semantics(
      label: entry.$2,
      selected: state == ZamerElectricIconState.selected,
      child: ExcludeSemantics(child: Image.asset(
        '$assetRoot/${entry.$1}_${state.name}.png',
        width: size,
        height: size,
        filterQuality: FilterQuality.high,
      )),
    );
  }
}
