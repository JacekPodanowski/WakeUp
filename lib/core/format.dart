/// Polish words for times: "za 3 godz. 25 min", "06:30", "pn śr pt".
library;

String two(int n) => n.toString().padLeft(2, '0');

String clock(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

/// "za 3 godz. 25 min", rounded up to the minute so it never says "za 0 min".
String inWords(Duration d) {
  if (d.inSeconds < 30) return 'za chwilę';
  final mins = (d.inSeconds / 60).ceil();
  final h = mins ~/ 60, m = mins % 60;
  if (h == 0) return 'za $m min';
  if (m == 0) return 'za $h godz.';
  return 'za $h godz. $m min';
}

/// A delay without "za": "4 godz. 30 min".
String span(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m min';
  if (m == 0) return '$h godz.';
  return '$h godz. $m min';
}

const dayShort = ['pn', 'wt', 'śr', 'cz', 'pt', 'sb', 'nd'];
const dayLetter = ['P', 'W', 'Ś', 'C', 'P', 'S', 'N'];

String daysWords(Set<int> days) {
  if (days.isEmpty) return 'jednorazowo';
  if (days.length == 7) return 'codziennie';
  if (days.length == 5 && days.every((d) => d <= 5)) return 'w dni robocze';
  if (days.length == 2 && days.containsAll({6, 7})) return 'w weekend';
  return [
    for (var d = 1; d <= 7; d++)
      if (days.contains(d)) dayShort[d - 1],
  ].join(' ');
}
