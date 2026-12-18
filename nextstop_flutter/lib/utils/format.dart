import 'package:intl/intl.dart';

/// "KL SENTRAL" -> "KL Sentral". Short all-caps words (KL, KTM, ETS) stay.
String titleCase(String s) {
  const keep = {'KL', 'KTM', 'ETS', 'KLIA', 'UKM', 'UiTM', 'USJ', 'MRT', 'LRT'};
  return s
      .split(' ')
      .map((w) {
        if (w.isEmpty) return w;
        if (keep.contains(w.toUpperCase())) return w.toUpperCase();
        if (w.contains('-')) {
          return w.split('-').map((p) => titleCase(p)).join('-');
        }
        final lower = w.toLowerCase();
        return lower[0].toUpperCase() + lower.substring(1);
      })
      .join(' ');
}

/// Short route label: "BATU CAVES - PULAU SEBANG" -> "Batu Caves ⇄ Pulau Sebang".
String routeLabel(String longName) {
  final parts = longName.split(RegExp(r'\s+-\s+|\s+KE\s+'));
  if (parts.length == 2) {
    return '${titleCase(parts[0])} ⇄ ${titleCase(parts[1])}';
  }
  return titleCase(longName);
}

DateTime? parseYmd(String ymd) {
  try {
    return DateFormat('yyyy-MM-dd').parseStrict(ymd);
  } catch (_) {
    return null;
  }
}

String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// "Today", "Tomorrow" or "Sat, 21 Dec".
String dayLabel(String date, String today) {
  if (date == today) return 'Today';
  final t = parseYmd(today);
  final d = parseYmd(date);
  if (t == null || d == null) return date;
  final diff = DateTime.utc(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  if (diff == 1) return 'Tomorrow';
  return DateFormat('EEE, d MMM').format(d);
}

/// "07:42:00" -> "07:42". Times past midnight ("24:10") become "00:10".
String hhmm(String t) {
  if (t.length < 5) return '--:--';
  final h = int.tryParse(t.substring(0, 2));
  if (h == null) return t.substring(0, 5);
  return '${(h % 24).toString().padLeft(2, '0')}${t.substring(2, 5)}';
}

/// Minutes after midnight for a GTFS time, which can go past 24:00.
int? minutesOf(String t) {
  final p = t.split(':');
  if (p.length < 2) return null;
  final h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  if (h == null || m == null) return null;
  return h * 60 + m;
}

String durationLabel(String dep, String arr) {
  final a = minutesOf(dep);
  var b = minutesOf(arr);
  if (a == null || b == null) return '';
  if (b < a) b += 24 * 60;
  final d = b - a;
  return d >= 60 ? '${d ~/ 60}h ${d % 60}m' : '${d}m';
}
