/// Runs synchronously between frames. If attachment fails restore the last
/// committed graph before propagating the error to the viewport retry loop.
void commitScene<T>(List<T> previous, List<T> next,
    void Function() clear, void Function(T) attach) {
  clear();
  try {
    for (final node in next) { attach(node); }
  } catch (_) {
    clear();
    for (final node in previous) { attach(node); }
    rethrow;
  }
}
