/// Conservative ru-RU length grammar. A bare long integer means millimetres.
/// Short quantities need a unit. Never extract digits from a larger sentence.
class SpokenDimension {
  static const _values = {
    'ноль':0,'нуль':0,'один':1,'одна':1,'два':2,'две':2,'три':3,'четыре':4,
    'пять':5,'шесть':6,'семь':7,'восемь':8,'девять':9,'десять':10,
    'одиннадцать':11,'двенадцать':12,'тринадцать':13,'четырнадцать':14,
    'пятнадцать':15,'шестнадцать':16,'семнадцать':17,'восемнадцать':18,
    'девятнадцать':19,'двадцать':20,'тридцать':30,'сорок':40,'пятьдесят':50,
    'шестьдесят':60,'семьдесят':70,'восемьдесят':80,'девяносто':90,
    'сто':100,'двести':200,'триста':300,'четыреста':400,'пятьсот':500,
    'шестьсот':600,'семьсот':700,'восемьсот':800,'девятьсот':900,
  };
  static const _units = {
    'метр':1000,'метра':1000,'метров':1000,'м':1000,
    'сантиметр':10,'сантиметра':10,'сантиметров':10,'см':10,
    'миллиметр':1,'миллиметра':1,'миллиметров':1,'мм':1,
  };

  static int? _integer(List<String> words) {
    if (words.isEmpty) return null;
    if (words.length == 1) {
      final n = int.tryParse(words.first);
      if (n != null) return n;
    }
    final k = words.indexWhere(const {'тысяча','тысячи','тысяч'}.contains);
    if (k >= 0) {
      if (words.sublist(k+1).any((w) => w.startsWith('тысяч'))) return null;
      final high = k == 0 ? 1 : _integer(words.take(k).toList());
      final low = k == words.length-1 ? 0 : _integer(words.sublist(k+1));
      if (high == null || high < 1 || high > 100 || low == null || low >= 1000) return null;
      return high * 1000 + low;
    }
    var number = 0, limit = 1000;
    for (final word in words) {
      final n = _values[word];
      if (n == null || n >= limit || (n == 0 && words.length > 1)) return null;
      number += n;
      limit = n >= 100 ? 100 : n >= 20 ? 10 : 0;
    }
    return number;
  }

  static int? parse(String phrase) {
    if (phrase.length > 160) return null;
    final clean = phrase.toLowerCase().trim().replaceAll('ё','е')
        .replaceAll(RegExp(r'[.!?]$'),'')
        .replaceAllMapped(RegExp(r'([0-9])([а-я])'), (m) => '${m[1]} ${m[2]}')
        .replaceAllMapped(RegExp(r'([а-я])([0-9])'), (m) => '${m[1]} ${m[2]}');
    if (!RegExp(r'^[а-я0-9.,\s]+$').hasMatch(clean)) return null;
    final parts = clean.split(RegExp(r'\s+'));
    final unitAt = parts.indexWhere(_units.containsKey);
    int? valid(int? mm) => mm != null && mm > 0 && mm <= 100000 ? mm : null;
    if (unitAt == -1) {
      final n = _integer(parts);
      return n != null && n >= 100 ? valid(n) : null;
    }
    final scale = _units[parts[unitAt]]!;
    final head = parts.take(unitAt).toList();
    final rest = parts.sublist(unitAt+1);
    if (head.length == 1 && RegExp(r'^\d+[.,]\d{1,3}$').hasMatch(head.first)) {
      if (rest.isNotEmpty) return null;
      final mm = double.parse(head.first.replaceAll(',', '.')) * scale;
      if (mm > 100000 || (mm-mm.round()).abs() > 1e-7) return null;
      return valid(mm.round());
    }
    if (head.length == 2 && const {'ноль','нуль','0'}.contains(head.first) &&
        scale == 1000 && rest.isEmpty) {
      final digit = _integer([head.last]);
      return digit != null && digit < 10 ? valid(digit * 100) : null;
    }
    final main = head.isEmpty && scale == 1000 && parts.first == 'метр'
        ? 1 : _integer(head);
    if (main == null || main > 100000) return null;
    if (rest.isEmpty) return valid(main * scale);
    final sub = _units[rest.last];
    if (sub == null) {
      // "три метра двадцать" uses two-place centimetre shorthand.
      final cm = _integer(rest);
      if (scale != 1000 || cm == null || cm < 10 || cm > 99) return null;
      return valid(main * 1000 + cm * 10);
    }
    if (sub >= scale) return null;
    final tail = _integer(rest.take(rest.length-1).toList());
    if (tail == null || tail >= scale ~/ sub) return null;
    return valid(main * scale + tail * sub);
  }
}
