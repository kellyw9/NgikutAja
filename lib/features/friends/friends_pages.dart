import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:permission_handler/permission_handler.dart' show Permission;

import '../../widgets/ui.dart';
import '../service/permission_service.dart';

/// Baris orang: avatar, nama, username, aksi di kanan.
class PersonRow extends StatelessWidget {
  const PersonRow(this.p, {super.key, this.sub, this.trailing, this.onTap});
  final Person p;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 8),
        child: Row(
          children: [
            Avatar(p.name, size: 40, tint: p.tint),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(sub ?? p.handle, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    ),
  );
}

/// Tombol pertemanan sesuai keadaan: tambah, terkirim (ketuk untuk batal), terima, atau sudah berteman.
class FriendButton extends StatelessWidget {
  const FriendButton(this.p, {super.key, this.expand = false});
  final Person p;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    void guard(VoidCallback f) {
      if (requireLogin(context)) f();
    }

    return switch (app.friendState(p.id)) {
      FriendState.none => NgButton(
        'Tambah teman',
        kind: BtnKind.secondary,
        size: BtnSize.md,
        icon: 'person_add',
        expand: expand,
        onPressed: () => guard(() {
          app.sendFriendRequest(p);
          showNgSnack(context, 'Permintaan pertemanan dikirim ke ${p.name}.');
        }),
      ),
      FriendState.sent => NgButton('Batalkan permintaan', kind: BtnKind.ghost, size: BtnSize.md, expand: expand, onPressed: () => app.cancelFriendRequest(p)),
      FriendState.incoming => NgButton(
        'Terima pertemanan',
        size: BtnSize.md,
        icon: 'check',
        expand: expand,
        onPressed: () => app.answerFriend(app.requestsIn.firstWhere((r) => r.from.id == p.id), accept: true),
      ),
      FriendState.friend => NgButton('Chat', kind: BtnKind.secondary, size: BtnSize.md, icon: 'chat_bubble', expand: expand, onPressed: () => openChat(context, p)),
    };
  }
}

void openChat(BuildContext context, Person p) => push(context, ChatPage(friend: p));

/// Teman dan permintaan pertemanan.
class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key, this.requests = false});

  /// Buka langsung di tab Permintaan.
  final bool requests;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  late String tab = widget.requests ? 'Permintaan' : 'Teman';

  Future<void> _more(Person p) async {
    final app = AppScope.read(context);
    final r = await showNgDialog(
      context,
      icon: 'person_remove',
      title: 'Hapus ${p.name} dari teman?',
      body: 'Riwayat chat kalian ikut hilang dari daftar. ${p.name} tidak diberi tahu.',
      actions: const [
        DialogAction('Batal', kind: BtnKind.secondary, value: false),
        DialogAction('Hapus teman', kind: BtnKind.dangerText, value: true),
      ],
    );
    if (r == true) app.unfriend(p);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final reqLabel = app.requestsIn.isEmpty ? 'Permintaan' : 'Permintaan (${app.requestsIn.length})';
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: 'Teman',
        actions: [IconBtn('person_add', label: 'Tambah teman', onTap: () => push(context, const AddFriendPage()))],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          TabStrip(
            items: ['Teman', reqLabel],
            active: tab == 'Teman' ? 'Teman' : reqLabel,
            onChanged: (v) => setState(() => tab = v == 'Teman' ? 'Teman' : 'Permintaan'),
          ),
          const SizedBox(height: 8),
          if (tab == 'Teman') ...[
            if (app.friends.isEmpty)
              EmptyState(
                icon: 'group',
                title: 'Belum ada teman',
                text: 'Teman bisa saling chat. Cari lewat username atau kontak HP.',
                action: NgButton('Tambah teman', kind: BtnKind.secondary, icon: 'person_add', onPressed: () => push(context, const AddFriendPage())),
              )
            else
              for (var i = 0; i < app.friends.length; i++) ...[
                if (i > 0) const NgDivider(inset: kMargin + 52),
                PersonRow(
                  app.friends[i],
                  onTap: () => openChat(context, app.friends[i]),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconBtn('chat_bubble', label: 'Chat dengan ${app.friends[i].name}', onTap: () => openChat(context, app.friends[i])),
                      IconBtn('more_vert', label: 'Pilihan untuk ${app.friends[i].name}', onTap: () => _more(app.friends[i])),
                    ],
                  ),
                ),
              ],
          ] else if (app.requestsIn.isEmpty)
            const EmptyState(icon: 'person_add', title: 'Tidak ada permintaan', text: 'Permintaan pertemanan yang masuk muncul di sini.')
          else
            for (var i = 0; i < app.requestsIn.length; i++) ...[
              if (i > 0) const NgDivider(inset: kMargin + 52),
              _RequestRow(app.requestsIn[i]),
            ],
        ],
      ),
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow(this.r);
  final FriendRequest r;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.read(context);
    // Satu baris seperti kotak masuk: terima di kanan, tolak sebagai ikon di sebelahnya.
    return PersonRow(
      r.from,
      sub: '${r.from.handle}, ${timeAgo(r.at, DateTime.now())}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NgButton('Terima', size: BtnSize.md, onPressed: () => app.answerFriend(r, accept: true)),
          IconBtn('close', label: 'Tolak permintaan ${r.from.name}', color: AppColors.muted, onTap: () => app.answerFriend(r, accept: false)),
        ],
      ),
    );
  }
}

/// Tambah teman: cari username, cari dari kontak, atau undang lewat pesan.
class AddFriendPage extends StatefulWidget {
  const AddFriendPage({super.key});

  @override
  State<AddFriendPage> createState() => _AddFriendPageState();
}

class _AddFriendPageState extends State<AddFriendPage> {
  final q = TextEditingController();
  Timer? _debounce;
  List<Person>? results;
  bool searching = false;
  int _seq = 0;

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v));
  }

  Future<void> _search(String v) async {
    final seq = ++_seq;
    if (v.trim().replaceFirst('@', '').length < 2) {
      setState(() => results = null);
      return;
    }
    setState(() => searching = true);
    List<Person> found;
    try {
      found = await AppScope.read(context).searchPeople(v);
    } catch (_) {
      found = const [];
    }
    if (!mounted || seq != _seq) return; // hasil pencarian lama yang datang terlambat
    setState(() {
      results = found;
      searching = false;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final r = results;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Tambah teman'),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 0),
            child: NgField(
              label: 'Cari username',
              icon: 'alternate_email',
              controller: q,
              hint: 'Misal: kevintbn',
              onChanged: _changed,
              helper: 'Ketik minimal 2 huruf dari username temanmu.',
            ),
          ),
          if (searching)
            const Padding(padding: EdgeInsets.all(kMargin), child: Center(child: SpinIcon()))
          else if (r != null && r.isEmpty)
            Padding(
              padding: const EdgeInsets.all(kMargin),
              child: Text('Tidak ada akun dengan username "${q.text.trim()}".', style: AppText.body.muted),
            )
          else if (r != null) ...[
            const SizedBox(height: 8),
            for (var i = 0; i < r.length; i++) ...[if (i > 0) const NgDivider(inset: kMargin + 52), PersonRow(r[i], trailing: FriendButton(r[i]))],
          ],
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: BoxList(
              children: [
                ListRow(
                  icon: 'group',
                  title: 'Cari dari kontak HP',
                  sub: 'Temukan teman yang nomornya ada di kontakmu',
                  onTap: () => push(context, const ContactFriendsPage()),
                ),
                ListRow(
                  icon: 'share',
                  title: 'Undang teman',
                  sub: 'Kirim ajakan lewat WhatsApp atau aplikasi lain',
                  onTap: () => shareText(
                    'Ayo rencanakan trip bareng di NgikutAja. Cari aku dengan username ${app.me.handle} setelah memasang aplikasinya.',
                    subject: 'Ajakan NgikutAja',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cari teman dari kontak HP. Izin kontak baru diminta di sini, setelah pengguna tahu alasannya.
class ContactFriendsPage extends StatefulWidget {
  const ContactFriendsPage({super.key});

  @override
  State<ContactFriendsPage> createState() => _ContactFriendsPageState();
}

class _ContactFriendsPageState extends State<ContactFriendsPage> {
  bool loading = false;
  String? error;
  List<Person>? found;
  int scanned = 0;

  Future<void> _scan() async {
    final app = AppScope.read(context);
    final match = app.onMatchContacts;
    if (match == null) {
      setState(() => error = 'Pencocokan kontak butuh akun yang tersambung ke server. Masuk dengan akun Google, lalu coba lagi.');
      return;
    }
    final ok = await PermissionService.requestPermission(context, Permission.contacts, 'Kontak');
    if (!ok || !mounted) {
      if (mounted) setState(() => error = 'Izin kontak tidak diberikan. Kamu tetap bisa mencari teman lewat username.');
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final contacts = await FlutterContacts.getAll(properties: {ContactProperty.phone});
      final phones = [
        for (final c in contacts)
          for (final p in c.phones) p.normalizedNumber ?? p.number,
      ];
      final people = await match(phones);
      if (!mounted) return;
      setState(() {
        scanned = contacts.length;
        found = people;
        loading = false;
      });
    } catch (e) {
      debugPrint('Kontak tidak bisa dibaca: $e');
      if (!mounted) return;
      setState(() {
        loading = false;
        error = 'Kontak tidak bisa dibaca. Coba lagi, atau cari teman lewat username.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = found;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Cari dari kontak'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
        children: [
          if (f == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: Gap(
                14,
                children: [
                  const IconTile('group', size: 56, fill: AppColors.tealPale),
                  Text('Temukan teman dari kontakmu', style: AppText.h2),
                  Text(
                    'NgikutAja mencocokkan nomor di kontakmu dengan akun yang mendaftarkan nomor HP di profil. '
                    'Nomor diubah menjadi kode acak sebelum dicocokkan, dan daftar kontakmu tidak disimpan.',
                    style: AppText.body,
                  ),
                  if (error != null) NgBanner(kind: BannerKind.warning, text: error),
                  NgButton('Izinkan dan cari', icon: 'search', expand: true, loading: loading, onPressed: loading ? null : _scan),
                ],
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 8),
              child: Text(
                f.isEmpty ? 'Belum ada kontakmu yang memakai NgikutAja.' : '${f.length} dari $scanned kontak memakai NgikutAja.',
                style: AppText.bodyStrong,
              ),
            ),
            for (var i = 0; i < f.length; i++) ...[if (i > 0) const NgDivider(inset: kMargin + 52), PersonRow(f[i], trailing: FriendButton(f[i]))],
          ],
        ],
      ),
    );
  }
}

String _clock(DateTime t) => fromMinutes(t.hour * 60 + t.minute);

/// "14.05" untuk hari ini, "Kemarin", atau tanggal.
String chatTime(DateTime t, DateTime now) {
  if (sameDay(t, now)) return _clock(t);
  if (sameDay(t, now.subtract(const Duration(days: 1)))) return 'Kemarin';
  return '${t.day} ${monthsShort[t.month - 1]}';
}

/// Kotak masuk: percakapan dengan teman (terbaru di atas) dan permintaan pertemanan.
class ChatListPage extends StatefulWidget {
  const ChatListPage({super.key, this.requests = false});

  /// Buka langsung di tab Permintaan.
  final bool requests;

  @override
  State<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends State<ChatListPage> {
  late bool requests = widget.requests;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.friendsByChat;
    final now = DateTime.now();
    final reqLabel = app.requestsIn.isEmpty ? 'Permintaan' : 'Permintaan (${app.requestsIn.length})';
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: 'Pesan',
        actions: [IconBtn('person_add', label: 'Tambah teman', onTap: () => push(context, const AddFriendPage()))],
      ),
      body: Column(
        children: [
          TabStrip(items: ['Pesan', reqLabel], active: requests ? reqLabel : 'Pesan', onChanged: (v) => setState(() => requests = v != 'Pesan')),
          Expanded(
            child: requests
                ? (app.requestsIn.isEmpty
                      ? const EmptyState(icon: 'person_add', title: 'Tidak ada permintaan', text: 'Permintaan pertemanan yang masuk muncul di sini.')
                      : ListView(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          children: [for (final r in app.requestsIn) _RequestRow(r)],
                        ))
                : list.isEmpty
                ? EmptyState(
                    icon: 'chat_bubble',
                    title: 'Belum ada teman untuk diajak chat',
                    text: 'Chat hanya bisa dengan teman. Tambahkan teman lewat username atau kontak HP.',
                    action: NgButton('Tambah teman', kind: BtnKind.secondary, icon: 'person_add', onPressed: () => push(context, const AddFriendPage())),
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [for (final p in list) _InboxRow(p, last: app.lastMessageWith(p.id), unread: app.isUnread(p.id), mine: app.me.id, now: now)],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Satu percakapan: avatar, nama dan waktu, potongan pesan terakhir, titik teal kalau belum dibaca.
class _InboxRow extends StatelessWidget {
  const _InboxRow(this.p, {required this.last, required this.unread, required this.mine, required this.now});
  final Person p;
  final ChatMessage? last;
  final bool unread;
  final String mine;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final m = last;
    final preview = m == null ? 'Belum ada pesan' : '${m.from == mine ? 'Kamu: ' : ''}${m.text}';
    return Semantics(
      button: true,
      label: '${p.name}${unread ? ', pesan baru' : ''}. $preview${m == null ? '' : ', ${chatTime(m.at, now)}'}',
      child: InkWell(
        onTap: () => openChat(context, p),
        focusColor: AppColors.teal.withValues(alpha: .18),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 10),
            child: Row(
              children: [
                Avatar(p.name, size: 52, tint: p.tint),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(p.name, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          if (m != null) ...[const SizedBox(width: 8), Text(chatTime(m.at, now), style: AppText.small.c(unread ? AppColors.ink : AppColors.muted))],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              preview,
                              style: unread ? AppText.smallStrong : AppText.small.muted,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (unread) ...[
                            const SizedBox(width: 8),
                            Container(width: 10, height: 10, decoration: const BoxDecoration(color: AppColors.teal, shape: BoxShape.circle)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Percakapan dengan satu teman.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.friend});
  final Person friend;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final input = TextEditingController();
  final scroll = ScrollController();
  StreamSubscription<List<ChatMessage>>? _sub;
  late final AppState _app;

  @override
  void initState() {
    super.initState();
    final app = _app = AppScope.read(context);
    app.openChatWith = widget.friend.id;
    WidgetsBinding.instance.addPostFrameCallback((_) => app.markChatRead(widget.friend.id));
    final watch = app.onWatchChat;
    if (watch != null) {
      _sub = watch(widget.friend.id).listen((list) => app.applyChat(widget.friend.id, list), onError: (Object _) {});
    }
  }

  @override
  void dispose() {
    if (_app.openChatWith == widget.friend.id) _app.openChatWith = null;
    final app = _app, id = widget.friend.id;
    WidgetsBinding.instance.addPostFrameCallback((_) => app.markChatRead(id));
    _sub?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _send() {
    final app = AppScope.read(context);
    if (app.sendMessage(widget.friend, input.text) == null) return;
    input.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final f = widget.friend;
    final friend = app.isFriend(f.id);
    // Terbaru di bawah: daftar dibalik supaya otomatis menempel ke pesan terakhir.
    final msgs = app.chatWith(f.id).reversed.toList();
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: f.name, sub: f.handle),
      body: Column(
        children: [
          Expanded(
            child: msgs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(kMargin),
                      child: Text(
                        friend ? 'Mulai obrolan dengan ${f.name}. Pesan hanya terlihat oleh kalian berdua.' : 'Kalian belum berteman.',
                        style: AppText.body.muted,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12),
                    itemCount: msgs.length,
                    itemBuilder: (_, i) {
                      final m = msgs[i];
                      final mine = m.from == app.me.id;
                      // Tanggal ditulis di atas pesan pertama setiap hari.
                      final firstOfDay = i == msgs.length - 1 || !sameDay(msgs[i + 1].at, m.at);
                      return Column(
                        children: [
                          if (firstOfDay)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(sameDay(m.at, now) ? 'Hari ini' : dateLong(m.at), style: AppText.small.muted),
                            ),
                          _Bubble(m, mine: mine),
                        ],
                      );
                    },
                  ),
          ),
          Material(
            color: AppColors.surface,
            child: SafeArea(
              top: false,
              child: Container(
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
                padding: const EdgeInsets.fromLTRB(kMargin, 8, 8, 8),
                child: friend
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: input,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 1000,
                              textCapitalization: TextCapitalization.sentences,
                              style: AppText.body,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: 'Tulis pesan',
                                counterText: '',
                                isDense: true,
                                filled: true,
                                fillColor: AppColors.surfaceSoft,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(AppRadius.control),
                                  borderSide: const BorderSide(color: AppColors.control),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(AppRadius.control),
                                  borderSide: const BorderSide(color: AppColors.control),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconBtn('arrow_forward', label: 'Kirim pesan', onTap: input.text.trim().isEmpty ? null : _send),
                        ],
                      )
                    : Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text('Chat hanya bisa dengan teman.', style: AppText.body.muted),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {required this.mine});
  final ChatMessage m;
  final bool mine;

  @override
  Widget build(BuildContext context) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .75),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: mine ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: mine ? null : Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(m.text, style: AppText.body.c(mine ? AppColors.white : AppColors.ink)),
            const SizedBox(height: 2),
            Text(_clock(m.at), style: AppText.small.c(mine ? AppColors.tealPale : AppColors.muted)),
          ],
        ),
      ),
    ),
  );
}
