import 'dart:convert';

import '../core/format.dart';
import 'models.dart';
import 'profile_directory.dart' show accountDeleted;

/// Split budget: pengeluaran, peserta tambahan, dan pelunasan. Semua angka rupiah bulat (int).
///
/// Penyimpanan (lihat TripStore / split_sync.dart), satu dokumen per catatan, tidak menaikkan version trip:
/// - trips/{tripId}/expenses/{id}     pengeluaran ([SplitExpense])
/// - trips/{tripId}/settlements/{id}  pelunasan ([Settlement])
/// - trips/{tripId}/guests/{id}       peserta tambahan ([SplitGuest]): nama saja, bukan anggota trip
/// - trips/{tripId}/splitMeta/legacy  tanda pemindahan data lama ([LegacyMark])
///
/// Peserta dicatat dengan id: uid untuk anggota, id peserta tambahan untuk yang lain. Setiap catatan
/// menyimpan nama saat dicatat ([SplitExpense.names]), supaya mantan anggota tetap bernama.

enum SplitMode {
  equal('Rata'),
  custom('Per orang');

  const SplitMode(this.label);
  final String label;
}

enum SettleStatus {
  pending('Menunggu konfirmasi'),
  confirmed('Dikonfirmasi'),
  rejected('Ditolak');

  const SettleStatus(this.label);
  final String label;
}

Map<String, int> _ints(Object? v) => {
  for (final e in (v as Map? ?? const {}).entries)
    if (e.value is num) '${e.key}': (e.value as num).toInt(),
};

Map<String, String> _names(Object? v) => {
  for (final e in (v as Map? ?? const {}).entries)
    if (e.value is String) '${e.key}': e.value as String,
};

int sumOf(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

class SplitExpense {
  SplitExpense({
    required this.id,
    required this.name,
    required this.cat,
    required this.amount,
    required this.day,
    required this.time,
    required this.paid,
    required this.shares,
    this.mode = SplitMode.equal,
    this.receipt,
    Map<String, String>? names,
    this.createdBy,
    this.createdAt,
    this.legacy = false,
  }) : names = names ?? {};

  final String id;
  String name;
  ExpenseCat cat;

  /// Total pengeluaran = jumlah [paid] = jumlah [shares].
  int amount;
  int day;
  String time;
  String? receipt;

  /// Pembayar -> jumlah yang dibayar.
  Map<String, int> paid;

  /// Yang ikut menanggung -> bagiannya (sudah termasuk pajak/servis).
  Map<String, int> shares;
  SplitMode mode;

  /// Nama saat dicatat, per id.
  Map<String, String> names;
  String? createdBy;
  int? createdAt;

  /// Hasil konversi data lama yang belum dipindah ke subkoleksi (hanya tampilan, belum ada dokumennya).
  final bool legacy;

  Map<String, dynamic> toMap() => {
    'name': name,
    'cat': cat.name,
    'amount': amount,
    'day': day,
    'time': time,
    'receipt': receipt,
    'paid': paid,
    'shares': shares,
    'mode': mode.name,
    'names': names,
    'createdBy': createdBy,
    'createdAt': createdAt,
  };

  /// Null kalau dokumennya rusak (diabaikan, aplikasi tidak crash).
  static SplitExpense? fromMap(String id, Map m) {
    try {
      return SplitExpense(
        id: id,
        name: m['name'] as String? ?? '',
        cat: ExpenseCat.values.asNameMap()[m['cat']] ?? ExpenseCat.lainnya,
        amount: (m['amount'] as num).toInt(),
        day: (m['day'] as num?)?.toInt() ?? 0,
        time: m['time'] as String? ?? '',
        receipt: m['receipt'] as String?,
        paid: _ints(m['paid']),
        shares: _ints(m['shares']),
        mode: SplitMode.values.asNameMap()[m['mode']] ?? SplitMode.custom,
        names: _names(m['names']),
        createdBy: m['createdBy'] as String?,
        createdAt: (m['createdAt'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  SplitExpense copy() => fromMap(id, jsonDecode(jsonEncode(toMap())) as Map)!;
}

class Settlement {
  Settlement({
    required this.id,
    required this.from,
    required this.to,
    required this.amount,
    required this.at,
    required this.status,
    required this.createdBy,
    this.decidedBy,
    this.decidedAt,
    Map<String, String>? names,
    this.legacy = false,
  }) : names = names ?? {};

  final String id;
  final String from;
  final String to;
  final int amount;

  /// Waktu dicatat (milidetik).
  final int at;
  SettleStatus status;
  final String createdBy;
  String? decidedBy;
  int? decidedAt;
  final Map<String, String> names;
  final bool legacy;

  Map<String, dynamic> toMap() => {
    'from': from,
    'to': to,
    'amount': amount,
    'at': at,
    'status': status.name,
    'createdBy': createdBy,
    if (decidedBy != null) 'decidedBy': decidedBy,
    if (decidedAt != null) 'decidedAt': decidedAt,
    'names': names,
  };

  static Settlement? fromMap(String id, Map m) {
    try {
      return Settlement(
        id: id,
        from: m['from'] as String,
        to: m['to'] as String,
        amount: (m['amount'] as num).toInt(),
        at: (m['at'] as num?)?.toInt() ?? 0,
        status: SettleStatus.values.asNameMap()[m['status']] ?? SettleStatus.pending,
        createdBy: m['createdBy'] as String? ?? '',
        decidedBy: m['decidedBy'] as String?,
        decidedAt: (m['decidedAt'] as num?)?.toInt(),
        names: _names(m['names']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Peserta tambahan: hanya di split budget, bukan anggota trip, tanpa akun.
class SplitGuest {
  SplitGuest({required this.id, required this.name, this.createdBy, this.createdAt});
  final String id;
  String name;
  final String? createdBy;
  final int? createdAt;

  Map<String, dynamic> toMap() => {'name': name, 'createdBy': createdBy, 'createdAt': createdAt};

  static SplitGuest? fromMap(String id, Map m) {
    final name = m['name'];
    if (name is! String) return null;
    return SplitGuest(id: id, name: name, createdBy: m['createdBy'] as String?, createdAt: (m['createdAt'] as num?)?.toInt());
  }
}

/// trips/{tripId}/splitMeta/legacy: id pengeluaran lama yang sudah dipindah, dan apakah tanda lunas lama
/// sudah jadi pelunasan. Pengeluaran lama dengan id lain (ditambah HP berkode lama) dipindah belakangan.
class LegacyMark {
  LegacyMark({Set<String>? ids, this.settled = false}) : ids = ids ?? {};
  final Set<String> ids;
  bool settled;

  Map<String, dynamic> toMap() => {'ids': ids.toList()..sort(), 'settled': settled};

  static LegacyMark? fromMap(Map? m) => m == null
      ? null
      : LegacyMark(ids: {...(m['ids'] as List? ?? const []).whereType<String>()}, settled: m['settled'] == true);
}

/// Data split budget satu trip di HP (dari server, cache Firestore, atau salinan offline).
class SplitData {
  final Map<String, SplitExpense> expenses = {};
  final Map<String, Settlement> settlements = {};
  final Map<String, SplitGuest> guests = {};
  LegacyMark? mark;

  bool get isEmpty => expenses.isEmpty && settlements.isEmpty && guests.isEmpty && mark == null;

  /// Untuk salinan offline.
  Map<String, dynamic> toJson() => {
    'expenses': {for (final e in expenses.values) e.id: e.toMap()},
    'settlements': {for (final s in settlements.values) s.id: s.toMap()},
    'guests': {for (final g in guests.values) g.id: g.toMap()},
    'mark': mark?.toMap(),
  };

  void readJson(Map m) {
    replace(
      expenses: [
        for (final e in (m['expenses'] as Map? ?? const {}).entries) ?SplitExpense.fromMap('${e.key}', e.value as Map),
      ],
      settlements: [
        for (final e in (m['settlements'] as Map? ?? const {}).entries) ?Settlement.fromMap('${e.key}', e.value as Map),
      ],
      guests: [
        for (final e in (m['guests'] as Map? ?? const {}).entries) ?SplitGuest.fromMap('${e.key}', e.value as Map),
      ],
    );
    mark = LegacyMark.fromMap(m['mark'] as Map?);
  }

  void replace({List<SplitExpense>? expenses, List<Settlement>? settlements, List<SplitGuest>? guests}) {
    if (expenses != null) {
      this.expenses
        ..clear()
        ..addAll({for (final e in expenses) e.id: e});
    }
    if (settlements != null) {
      this.settlements
        ..clear()
        ..addAll({for (final s in settlements) s.id: s});
    }
    if (guests != null) {
      this.guests
        ..clear()
        ..addAll({for (final g in guests) g.id: g});
    }
  }
}

// ---------------------------------------------------------------- PERHITUNGAN

/// Penerima sisa pembulatan: pembayar dengan jumlah terbesar yang ikut menanggung; kalau tidak ada
/// pembayar yang ikut, orang pertama di [ids].
String remainderTarget(Map<String, int> paid, List<String> ids) {
  String? best;
  for (final e in paid.entries) {
    if (!ids.contains(e.key)) continue;
    if (best == null || e.value > paid[best]!) best = e.key;
  }
  return best ?? ids.first;
}

/// Bagi [total] rata ke [ids]. Sisa pembulatan rupiah ke pembayar ([remainderTarget]).
Map<String, int> splitEqual(int total, List<String> ids, Map<String, int> paid) {
  if (ids.isEmpty) return {};
  final base = total ~/ ids.length;
  final out = {for (final id in ids) id: base};
  out[remainderTarget(paid, ids)] = out[remainderTarget(paid, ids)]! + total - base * ids.length;
  return out;
}

/// Bagi [extra] (pajak/servis) sebanding dengan [shares]. Sisa pembulatan ke pembayar.
/// Semua bagian 0: dibagi rata.
Map<String, int> spreadProportional(int extra, Map<String, int> shares, Map<String, int> paid) {
  final ids = shares.keys.toList();
  if (ids.isEmpty) return {};
  final weight = sumOf(shares);
  if (weight <= 0) return splitEqual(extra, ids, paid);
  final out = {for (final id in ids) id: extra * shares[id]! ~/ weight};
  final t = remainderTarget(paid, ids);
  out[t] = out[t]! + extra - sumOf(out);
  return out;
}

/// Tambahkan pajak/servis ke bagian tiap orang. [percent] (mis. 11 atau 15,5) dihitung dari jumlah
/// bagian; atau [nominal] rupiah. Hasil: bagian baru.
Map<String, int> addTax(Map<String, int> shares, Map<String, int> paid, {double? percent, int? nominal}) {
  final extra = nominal ?? (sumOf(shares) * (percent ?? 0) / 100).round();
  final add = spreadProportional(extra, shares, paid);
  return {for (final e in shares.entries) e.key: e.value + (add[e.key] ?? 0)};
}

/// Pesan kesalahan isi pengeluaran, atau null kalau valid.
String? validateExpense(SplitExpense e) {
  if (e.name.trim().isEmpty) return 'Nama pengeluaran wajib diisi.';
  if (e.amount <= 0) return 'Isi total pengeluaran.';
  if (e.paid.isEmpty) return 'Pilih siapa yang membayar.';
  if (e.paid.values.any((v) => v <= 0)) return 'Isi jumlah yang dibayar tiap pembayar.';
  final p = sumOf(e.paid);
  if (p != e.amount) return 'Jumlah yang dibayar ${rp(p)}, harus sama dengan total ${rp(e.amount)}.';
  if (e.shares.isEmpty) return 'Pilih siapa saja yang ikut menanggung.';
  if (e.shares.values.any((v) => v < 0)) return 'Bagian tidak boleh minus.';
  final s = sumOf(e.shares);
  if (s != e.amount) return 'Jumlah bagian ${rp(s)}, harus sama dengan total ${rp(e.amount)}.';
  return null;
}

/// Saran transfer: dari saldo minus ke saldo plus, nominal terbesar dulu (seminimal mungkin).
class Transfer {
  const Transfer(this.from, this.to, this.amount);
  final String from;
  final String to;
  final int amount;

  @override
  bool operator ==(Object other) => other is Transfer && other.from == from && other.to == to && other.amount == amount;

  @override
  int get hashCode => Object.hash(from, to, amount);

  @override
  String toString() => '$from->$to:$amount';
}

List<Transfer> suggestTransfers(Map<String, int> balance) {
  final debt = [for (final e in balance.entries) if (e.value < 0) [e.key, -e.value]];
  final cred = [for (final e in balance.entries) if (e.value > 0) [e.key, e.value]];
  int cmp(List a, List b) {
    final c = (b[1] as int).compareTo(a[1] as int);
    return c != 0 ? c : (a[0] as String).compareTo(b[0] as String);
  }

  final out = <Transfer>[];
  while (debt.isNotEmpty && cred.isNotEmpty) {
    debt.sort(cmp);
    cred.sort(cmp);
    final d = debt.first, c = cred.first;
    final amt = (d[1] as int) < (c[1] as int) ? d[1] as int : c[1] as int;
    out.add(Transfer(d[0] as String, c[0] as String, amt));
    d[1] = (d[1] as int) - amt;
    c[1] = (c[1] as int) - amt;
    if (d[1] == 0) debt.remove(d);
    if (c[1] == 0) cred.remove(c);
  }
  return out;
}

// ---------------------------------------------------------------- DATA LAMA

/// FNV-1a 32-bit: sama di semua HP (String.hashCode tidak dijamin sama antar-proses).
String stableId(String prefix, String text) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(text)) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return '$prefix${h.toRadixString(36)}';
}

/// Id peserta tambahan hasil pemindahan data lama untuk nama [name] (sama di semua HP).
String legacyGuestId(String name) => stableId('g', name.trim().toLowerCase());

/// Hasil konversi data lama (field expenses dan settled di dokumen trip).
class LegacySplit {
  LegacySplit(this.guests, this.expenses, this.settlements);
  final List<SplitGuest> guests;
  final List<SplitExpense> expenses;
  final List<Settlement> settlements;
  bool get isEmpty => expenses.isEmpty && settlements.isEmpty;
}

/// Ubah pengeluaran lama (dibayar satu orang, dicatat dengan nama depan, dibagi rata ke semua anggota)
/// ke format baru. Deterministik: dua HP dengan data yang sama menghasilkan id dan isi yang sama.
/// - Anggota ber-UID: id = uid. Anggota lama tanpa UID dan nama pembayar yang tidak cocok dengan anggota
///   mana pun: peserta tambahan dengan id [legacyGuestId].
/// - Pengeluaran yang id-nya sudah ada di [mark] dilewati.
/// - Tanda lunas lama ("Nama>Nama") jadi pelunasan dikonfirmasi sebesar saran transfer lama saat itu,
///   hanya kalau [mark] belum mencatatnya.
LegacySplit legacySplit(Trip t, {LegacyMark? mark, String by = '', int at = 0}) {
  final guests = <String, SplitGuest>{};
  final names = <String, String>{};
  String idOfMember(Member m) {
    final id = m.uid ?? legacyGuestId(m.name);
    names[id] = m.name;
    if (m.uid == null) guests[id] = SplitGuest(id: id, name: m.name, createdBy: by, createdAt: at);
    return id;
  }

  final memberIds = <String>[];
  for (final m in t.members) {
    final id = idOfMember(m);
    if (!memberIds.contains(id)) memberIds.add(id);
  }
  String idOfFirst(String first) {
    final m = t.members.where((m) => m.first == first).firstOrNull;
    if (m != null) return idOfMember(m);
    final id = legacyGuestId(first);
    names[id] = first;
    guests[id] = SplitGuest(id: id, name: first, createdBy: by, createdAt: at);
    return id;
  }

  final expenses = <SplitExpense>[];
  for (final e in t.expenses) {
    if (mark != null && mark.ids.contains(e.id)) continue;
    final payer = idOfFirst(e.by);
    final paid = {payer: e.amount};
    final ids = memberIds.isEmpty ? [payer] : memberIds;
    expenses.add(
      SplitExpense(
        id: e.id,
        name: e.name,
        cat: e.cat,
        amount: e.amount,
        day: e.day,
        time: e.time,
        receipt: e.receipt,
        paid: paid,
        shares: splitEqual(e.amount, ids, paid),
        mode: SplitMode.equal,
        names: {for (final id in {payer, ...ids}) id: names[id]!},
        createdBy: by,
        createdAt: at,
        legacy: true,
      ),
    );
  }

  final settlements = <Settlement>[];
  if (!(mark?.settled ?? false) && t.settled.isNotEmpty) {
    for (final (from, to, amt) in legacySuggestions(t)) {
      if (!t.settled.contains('$from>$to')) continue;
      final f = idOfFirst(from), k = idOfFirst(to);
      settlements.add(
        Settlement(
          id: stableId('lunas', '$from>$to'),
          from: f,
          to: k,
          amount: amt,
          at: at,
          status: SettleStatus.confirmed,
          createdBy: by,
          decidedBy: by,
          decidedAt: at,
          names: {f: names[f]!, k: names[k]!},
          legacy: true,
        ),
      );
    }
  }
  return LegacySplit(guests.values.toList(), expenses, settlements);
}

/// Saran transfer versi lama (split_budget_page sebelum dirombak, mode Rata), dengan nama depan.
/// Dipakai hanya untuk menghitung besar pelunasan dari tanda lunas lama.
List<(String, String, int)> legacySuggestions(Trip t) {
  final total = t.expenses.fold(0, (a, e) => a + e.amount);
  final members = t.members;
  final parts = members.length;
  int shareOf(Member m) => parts == 0 ? 0 : (total / parts).round();
  int paidBy(Member m) => t.expenses.where((e) => e.by == m.first).fold(0, (a, e) => a + e.amount);
  final net = {for (final m in members) m.first: paidBy(m) - shareOf(m)};
  final debt = [
    for (final e in net.entries)
      if (e.value < 0) [e.key, -e.value],
  ];
  final cred = [
    for (final e in net.entries)
      if (e.value > 0) [e.key, e.value],
  ];
  final settle = <(String, String, int)>[];
  var di = 0, ci = 0;
  while (di < debt.length && ci < cred.length) {
    final amt = (debt[di][1] as int) < (cred[ci][1] as int) ? debt[di][1] as int : cred[ci][1] as int;
    if (amt > 0) settle.add((debt[di][0] as String, cred[ci][0] as String, amt));
    debt[di][1] = (debt[di][1] as int) - amt;
    cred[ci][1] = (cred[ci][1] as int) - amt;
    if (debt[di][1] == 0) di++;
    if (cred[ci][1] == 0) ci++;
  }
  return settle;
}

/// Pengeluaran lama yang belum dipindah ke subkoleksi (atau tanda lunas lama yang belum jadi pelunasan).
bool hasLegacyToMove(Trip t) {
  final mark = t.split.mark;
  return t.expenses.any((e) => !(mark?.ids.contains(e.id) ?? false)) || (!(mark?.settled ?? false) && t.settled.isNotEmpty);
}

// ---------------------------------------------------------------- RINGKASAN

/// [former]: keluar atau dikeluarkan dari trip, akunnya masih ada. [deleted]: bukan anggota lagi karena
/// akunnya dihapus. Keduanya tetap tampil dengan nama dari catatan, dan saldonya tetap dihitung.
enum PersonKind { member, guest, former, deleted }

class SplitPerson {
  const SplitPerson(this.id, this.name, this.kind, {this.tint = 0});
  final String id;
  final String name;
  final PersonKind kind;
  final int tint;

  /// Punya akun aplikasi yang masih ada (avatar dari profil).
  bool get hasAccount => kind == PersonKind.member || kind == PersonKind.former;

  /// Bisa mengonfirmasi sendiri pelunasan yang ditujukan kepadanya: hanya anggota trip. Untuk yang lain
  /// (peserta tambahan, mantan anggota, akun dihapus) pemilik/editor yang mencatat dan mengonfirmasi.
  bool get canConfirm => kind == PersonKind.member;

  String? get label => switch (kind) {
    PersonKind.member => null,
    PersonKind.guest => 'peserta tambahan',
    PersonKind.former => 'mantan anggota',
    PersonKind.deleted => 'akun dihapus',
  };

  String get first => name.split(' ').first;
}

/// Ringkasan split budget satu trip: catatan di subkoleksi ditambah data lama yang belum dipindah.
class SplitBook {
  SplitBook._(this.people, this.expenses, this.settlements);

  factory SplitBook.of(Trip t) {
    final d = t.split;
    final legacy = legacySplit(t, mark: d.mark);
    final expenses = [
      ...d.expenses.values,
      for (final e in legacy.expenses)
        if (!d.expenses.containsKey(e.id)) e,
    ]..sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : a.time.compareTo(b.time));
    final settlements = [
      ...d.settlements.values,
      for (final s in legacy.settlements)
        if (!d.settlements.containsKey(s.id)) s,
    ]..sort((a, b) => b.at.compareTo(a.at));

    final people = <String, SplitPerson>{};
    for (final m in t.members) {
      if (m.uid != null) people[m.uid!] = SplitPerson(m.uid!, m.name, PersonKind.member, tint: m.tint);
    }
    for (final g in [...d.guests.values, ...legacy.guests]) {
      people.putIfAbsent(g.id, () => SplitPerson(g.id, g.name, PersonKind.guest, tint: g.name.length % 6));
    }
    // Disebut di catatan tapi bukan anggota atau peserta tambahan: mantan anggota (keluar atau dikeluarkan),
    // atau akun yang sudah dihapus (lihat Profiles).
    final named = <String, String>{};
    for (final e in expenses) {
      named.addAll(e.names);
    }
    for (final s in settlements) {
      named.addAll(s.names);
    }
    void former(String id) => people.putIfAbsent(id, () => _outsider(id, named[id]));
    for (final e in expenses) {
      [...e.paid.keys, ...e.shares.keys].forEach(former);
    }
    for (final s in settlements) {
      former(s.from);
      former(s.to);
    }
    return SplitBook._(people, expenses, settlements);
  }

  final Map<String, SplitPerson> people;
  final List<SplitExpense> expenses;
  final List<Settlement> settlements;

  SplitPerson person(String id) => people[id] ?? _outsider(id, null);

  static SplitPerson _outsider(String id, String? name) =>
      SplitPerson(id, name ?? 'Mantan anggota', accountDeleted(id) ? PersonKind.deleted : PersonKind.former, tint: (name ?? '').length % 6);

  /// Yang bisa dipilih di pengeluaran baru: anggota dan peserta tambahan (bukan mantan anggota / akun dihapus).
  List<SplitPerson> get active => [for (final p in people.values) if (p.kind == PersonKind.member || p.kind == PersonKind.guest) p];

  int get total => expenses.fold(0, (a, e) => a + e.amount);

  late final Map<String, int> paid = _sum((e) => e.paid);
  late final Map<String, int> owed = _sum((e) => e.shares);

  Map<String, int> _sum(Map<String, int> Function(SplitExpense e) pick) {
    final out = <String, int>{};
    for (final e in expenses) {
      for (final x in pick(e).entries) {
        out[x.key] = (out[x.key] ?? 0) + x.value;
      }
    }
    return out;
  }

  /// Pelunasan dikonfirmasi: yang dikirim (+) dikurangi yang diterima (-), per orang.
  late final Map<String, int> settledNet = () {
    final out = <String, int>{};
    for (final s in settlements.where((s) => s.status == SettleStatus.confirmed)) {
      out[s.from] = (out[s.from] ?? 0) + s.amount;
      out[s.to] = (out[s.to] ?? 0) - s.amount;
    }
    return out;
  }();

  /// Saldo = dibayar - bagian + pelunasan dikirim - pelunasan diterima. Plus: menerima, minus: berutang.
  late final Map<String, int> balance = {
    for (final id in people.keys) id: (paid[id] ?? 0) - (owed[id] ?? 0) + (settledNet[id] ?? 0),
  };

  late final List<Transfer> suggestions = suggestTransfers(balance);

  /// Pelunasan yang menunggu konfirmasi.
  List<Settlement> get pending => [for (final s in settlements) if (s.status == SettleStatus.pending) s];

  /// Orang yang disebut di pengeluaran atau pelunasan mana pun (tidak boleh dihapus dari peserta tambahan).
  bool isUsed(String id) =>
      expenses.any((e) => e.paid.containsKey(id) || e.shares.containsKey(id)) || settlements.any((s) => s.from == id || s.to == id);
}

// ---------------------------------------------------------------- HUBUNGKAN KE ANGGOTA

/// Hasil [linkGuest]: catatan yang ditulis ulang dan pelunasan yang dihapus.
class GuestLink {
  final List<SplitExpense> expenses = [];
  final List<Settlement> settlements = [];
  final List<String> removedSettlements = [];

  /// Pelunasan yang dikembalikan ke "menunggu konfirmasi" (lihat [linkGuest]).
  final List<String> reopened = [];
}

/// "Hubungkan ke anggota": semua pengeluaran (paid, shares, names) dan pelunasan (from, to, names) yang memakai
/// id [guestId] (peserta tambahan, atau uid mantan anggota / akun dihapus) dipindah ke [uid] (anggota bernama [name]). Pengeluaran yang memuat keduanya:
/// jumlahnya digabung (pembagian jadi Per orang, karena tidak rata lagi). Pelunasan antara peserta itu dan
/// [uid] sendiri dihapus (jadi dari dan ke orang yang sama; saldo gabungannya tidak berubah).
///
/// Pelunasan yang sudah dikonfirmasi dan sekarang menjadi utang [by] (yang menghubungkan) ke anggota trip
/// ([memberIds]) dikembalikan ke menunggu konfirmasi: si pengutang tidak boleh mengonfirmasi utangnya sendiri
/// ke anggota (selfConfirm di firestore.rules), jadi penerimanya atau pemilik/editor lain yang mengonfirmasi.
GuestLink linkGuest(SplitData d, String guestId, String uid, String name, {required String by, required Set<String> memberIds}) {
  final out = GuestLink();
  Map<String, int> merge(Map<String, int> m) {
    if (!m.containsKey(guestId)) return m;
    final r = {...m};
    final v = r.remove(guestId)!;
    r[uid] = (r[uid] ?? 0) + v;
    return r;
  }

  Map<String, String> rename(Map<String, String> m) => {
    for (final e in m.entries)
      if (e.key != guestId) e.key: e.value,
    if (m.containsKey(guestId) || m.containsKey(uid)) uid: name,
  };

  for (final e in d.expenses.values) {
    if (!e.paid.containsKey(guestId) && !e.shares.containsKey(guestId)) continue;
    final c = e.copy();
    if (c.shares.containsKey(guestId) && c.shares.containsKey(uid)) c.mode = SplitMode.custom;
    c
      ..paid = merge(c.paid)
      ..shares = merge(c.shares)
      ..names = rename({...c.names, if (!c.names.containsKey(uid)) uid: name});
    out.expenses.add(c);
  }
  for (final s in d.settlements.values) {
    if (s.from != guestId && s.to != guestId) continue;
    final from = s.from == guestId ? uid : s.from;
    final to = s.to == guestId ? uid : s.to;
    if (from == to) {
      out.removedSettlements.add(s.id);
      continue;
    }
    final reopen = s.status == SettleStatus.confirmed && from == by && memberIds.contains(to);
    final n = Settlement(
      id: s.id,
      from: from,
      to: to,
      amount: s.amount,
      at: s.at,
      status: reopen ? SettleStatus.pending : s.status,
      createdBy: s.createdBy,
      decidedBy: reopen ? null : s.decidedBy,
      decidedAt: reopen ? null : s.decidedAt,
      names: {
        for (final e in s.names.entries)
          if (e.key != guestId) e.key: e.value,
        uid: name,
      },
    );
    if (reopen) out.reopened.add(s.id);
    out.settlements.add(n);
  }
  return out;
}
