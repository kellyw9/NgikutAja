/// Format angka gaya Indonesia: Rp25.000, 1.240, 4,8.
String thousands(int n) {
  final s = n.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
    buf.write(s[i]);
  }
  return (n < 0 ? '-' : '') + buf.toString();
}

String rp(int n) => n < 0 ? '−Rp${thousands(-n)}' : 'Rp${thousands(n)}';

/// Angka ringkas untuk jumlah suka dan adopsi di kartu: 486, 1,2 rb, 12 rb, 1,2 jt.
String compactCount(int n) {
  String short(double v) {
    final s = v < 10 ? decimal(v) : v.floor().toString();
    return s.endsWith(',0') ? s.substring(0, s.length - 2) : s;
  }

  if (n < 1000) return '$n';
  if (n < 1000000) return '${short(n / 1000)} rb';
  return '${short(n / 1000000)} jt';
}

String decimal(double v, [int digits = 1]) => v.toStringAsFixed(digits).replaceAll('.', ',');

/// Ambil angka dari teks rupiah yang diketik ("Rp25.000" -> 25000).
int parseRupiah(String text) => int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

const monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
const monthsLong = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
const weekdaysLong = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
const weekdaysShort = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

/// "Sabtu, 12 Des 2026"
String dateLong(DateTime d) => '${weekdaysLong[d.weekday - 1]}, ${d.day} ${monthsShort[d.month - 1]} ${d.year}';

/// "Okt 2026"
String monthYear(DateTime d) => '${monthsShort[d.month - 1]} ${d.year}';

/// Waktu relatif untuk komentar: "Baru saja", "5 menit lalu", "2 jam lalu", "Kemarin", "12 Des".
String timeAgo(DateTime t, DateTime now) {
  final diff = now.difference(t);
  if (diff.inMinutes < 1) return 'Baru saja';
  if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
  final day = DateTime(t.year, t.month, t.day), today = DateTime(now.year, now.month, now.day);
  if (day == today) return '${diff.inHours} jam lalu';
  if (today.difference(day).inDays == 1) return 'Kemarin';
  return '${t.day} ${monthsShort[t.month - 1]}${t.year == now.year ? '' : ' ${t.year}'}';
}

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// "Sab, 12 Des"
String dateShort(DateTime d) => '${weekdaysShort[d.weekday - 1]}, ${d.day} ${monthsShort[d.month - 1]}';

/// "12–14 Des 2026" atau "30 Nov–2 Des 2026"
String dateRange(DateTime a, DateTime b) {
  if (a.month == b.month && a.year == b.year) {
    return a.day == b.day ? '${a.day} ${monthsShort[a.month - 1]} ${a.year}' : '${a.day}–${b.day} ${monthsShort[a.month - 1]} ${a.year}';
  }
  return '${a.day} ${monthsShort[a.month - 1]}–${b.day} ${monthsShort[b.month - 1]} ${b.year}';
}

/// Jam "08.30" <-> menit sejak 00.00.
int toMinutes(String hhmm) {
  final p = hhmm.split('.');
  return (int.tryParse(p[0]) ?? 0) * 60 + (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
}

String fromMinutes(int m) {
  final v = m.clamp(0, 24 * 60 - 1);
  return '${(v ~/ 60).toString().padLeft(2, '0')}.${(v % 60).toString().padLeft(2, '0')}';
}

/// "1 jam 30 menit", "2 jam", "45 menit"
String durationText(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m menit';
  if (m == 0) return '$h jam';
  return '$h jam $m menit';
}

bool isValidTime(String s) => RegExp(r'^([01]?\d|2[0-3])[.:]([0-5]\d)$').hasMatch(s.trim());

String normalizeTime(String s) {
  final p = s.trim().split(RegExp(r'[.:]'));
  return '${p[0].padLeft(2, '0')}.${p[1]}';
}
