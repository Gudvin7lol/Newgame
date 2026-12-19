/// Visual space allocations only. Dimensions, labels and positions are
/// intentionally independent of phase, protection and terminal assignments.
class DinAllocation {
  DinAllocation({required Iterable<String> points, this.width = 1, this.model = '',
      this.row, this.slot}) : points = List.unmodifiable(points);

  final List<String> points;
  final int width;
  final String model;
  final int? row, slot;
  bool get pinned => row != null;

  bool matches(Iterable<String> current) =>
      current.length == points.length && current.toSet().containsAll(points);

  void validate() {
    if (width < 1 || width > 6 || (row == null) != (slot == null) ||
        (row != null && (row! < 0 || slot! < 0)) ||
        points.isEmpty || points.toSet().length != points.length) {
      throw const FormatException('Проверь место и ширину аппарата.');
    }
  }

  Map<String, dynamic> toJson() => {
    'points': points, 'width': width, 'model': model, 'row': row, 'slot': slot,
  };

  factory DinAllocation.fromJson(Map<String, dynamic> j) => DinAllocation(
    points: List<String>.from(j['points'] as List),
    width: j['width'] as int, model: j['model'] as String? ?? '',
    row: j['row'] as int?, slot: j['slot'] as int?,
  );
}

class ElectricalDinDraft {
  ElectricalDinDraft({this.rows = 0, this.columns = 12, this.reserved = 0,
    this.reservePercent = 0, this.inputSku, this.faultKa,
    Map<String, String>? rcdSkus, Map<String, DinAllocation>? items})
    : items = items ?? {}, rcdSkus = rcdSkus ?? {};

  int reservePercent;
  String? inputSku;
  double? faultKa;
  final Map<String, String> rcdSkus;

  // 0 chooses the number of rails dynamically. Slots and rails are zero based.
  int rows, columns, reserved;
  final Map<String, DinAllocation> items;
  static const sizes = [6, 8, 12, 18, 24];
  static const maxRows = 8;

  void validate() {
    if (rows < 0 || rows > maxRows || !sizes.contains(columns) ||
        !const [0,10,20,30].contains(reservePercent) ||
        (faultKa != null && (!faultKa!.isFinite || faultKa! <= 0)) ||
        reserved < 0 || reserved > columns) {
      throw const FormatException('Проверь размеры щита и резерв.');
    }
    for (final item in items.values) {
      item.validate();
    }
  }

  Map<String, dynamic> toJson() => {
    'rows': rows, 'columns': columns, 'reserved': reserved,
    if (reservePercent != 0) 'reservePercent': reservePercent,
    if (inputSku != null) 'inputSku': inputSku,
    if (faultKa != null) 'faultKa': faultKa,
    if (rcdSkus.isNotEmpty) 'rcdSkus': {...rcdSkus},
    'items': items.map((k, v) => MapEntry(k, v.toJson())),
  };

  factory ElectricalDinDraft.fromJson(Map<String, dynamic> j) {
    final value = ElectricalDinDraft(rows: j['rows'] as int, columns: j['columns'] as int,
      reservePercent: j['reservePercent'] as int? ?? 0,
      inputSku: j['inputSku'] as String?, faultKa: (j['faultKa'] as num?)?.toDouble(),
      rcdSkus: Map<String,String>.from(j['rcdSkus'] as Map? ?? {}),
      reserved: j['reserved'] as int, items: (j['items'] as Map).map((id, raw) =>
        MapEntry(id as String, DinAllocation.fromJson(Map<String, dynamic>.from(raw as Map)))));
    value.validate();
    return value;
  }
}
