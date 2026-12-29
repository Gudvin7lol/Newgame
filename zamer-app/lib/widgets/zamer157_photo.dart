import 'package:flutter/material.dart';

/// The grid decodes one small image. The larger one is loaded on long press.
class Zamer157Photo extends StatelessWidget {
  const Zamer157Photo({super.key, required this.id, required this.fallback, this.side});
  final String id;
  final Widget fallback;
  final double? side;

  @override
  Widget build(BuildContext context) {
    final path = 'assets/zamer157/thumb/$id.webp';
    final image = Image.asset(path, fit: BoxFit.contain, cacheWidth: 320,
      filterQuality: FilterQuality.medium, errorBuilder: (_, error, stack) => fallback);
    return SizedBox(
      width: side, height: side,
      child: GestureDetector(
        onLongPress: () => showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: AspectRatio(aspectRatio: 1, child: Stack(fit: StackFit.expand, children: [
              InteractiveViewer(minScale: 1, maxScale: 4, child: Image.asset(
                'assets/zamer157/photo/$id.webp', fit: BoxFit.contain,
                errorBuilder: (_, error, stack) => image,
              )),
              Positioned(top: 6, right: 6, child: IconButton.filledTonal(
                tooltip: 'Закрыть', icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              )),
            ])),
          ),
        ),
        child: image,
      ),
    );
  }
}
