import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'billing.dart';
import '../screens/freeze.dart';
import 'common.dart';

void openMember(BuildContext context, String id, [Future<void> Function()? after]) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MemberPage(id))).then((_) => after?.call());

class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});
  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  String _q = '', _filter = 'all';
  Timer? _wait;
  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: TextField(
          decoration: const InputDecoration(labelText: 'Nama, kode, atau nomor', prefixIcon: Icon(Icons.search)),
          onChanged: (v) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 350), () => setState(() => _q = v.trim()));
          },
        ),
      ),
      Expanded(
        child: Loaded(
          key: ValueKey('$_q|$_filter'),
          (s) => s.ask('GET', '/members?q=${Uri.encodeQueryComponent(_q)}&status=$_filter'),
          (context, d, reload) {
            final l = d as List;
            return PageList(
              onRefresh: reload,
              children: [
                Choice(
                  const {'all': 'Semua', 'active': 'Aktif', 'inactive': 'Tidak aktif', 'owing': 'Ada tagihan'},
                  _filter,
                  (v) => setState(() => _filter = v),
                ),
                FilledButton.icon(
                  onPressed: () => newMember(context, reload),
                  icon: const Icon(Icons.add),
                  label: const Text('Member baru'),
                ),
                Panel(
                  children: [
                    Lines([
                      for (final x in l)
                        PersonLine(
                          '${x['name']}',
                          '${x['code']} · ${x['branch']}',
                          pills: [
                            x['active'] == true
                                ? Pill('Sampai ${tglIso(x['until'])}', Mood.good)
                                : Pill(
                                    x['status'] == 'registered' ? 'Baru mendaftar' : 'Tidak aktif',
                                    x['status'] == 'registered' ? Mood.plain : Mood.bad,
                                  ),
                            if (x['owing'] == true) const Pill('Ada tagihan', Mood.warn),
                          ],
                          onTap: () => openMember(context, x['id'], reload),
                        ),
                    ], empty: 'Tidak ada member yang cocok.'),
                  ],
                ),
                if (l.length == 50) const Muted('Menampilkan 50 member terbaru. Pakai pencarian untuk yang lain.'),
              ],
            );
          },
        ),
      ),
    ],
  );
}

List<Field> _personal([Map m = const {}]) => [
  Field.text('name', 'Nama lengkap', value: m['name'], required: true, caps: TextCapitalization.words),
  Field.text('phone', 'Nomor WhatsApp', value: m['phone'], required: true, type: TextInputType.phone),
  Field.text('email', 'Email', value: m['email'], type: TextInputType.emailAddress),
  Field.date('born', 'Tanggal lahir', value: m['born'], required: m.isEmpty || m['born'] != null),
  Field.pick('sex', 'Jenis kelamin', const {null: 'Belum diisi', 'P': 'Perempuan', 'L': 'Laki-laki'}, value: m['sex']),
  Field.text('address', 'Alamat', value: m['address'], caps: TextCapitalization.sentences),
  Field.text('emergencyName', 'Kontak darurat', value: m['emergency_name'], caps: TextCapitalization.words),
  Field.text('emergencyPhone', 'Nomor darurat', value: m['emergency_phone'], type: TextInputType.phone),
  Field.text(
    'guardianName',
    'Orang tua atau wali',
    value: m['guardian_name'],
    help: 'Wajib di bawah 18 tahun',
    caps: TextCapitalization.words,
  ),
];

Future<void> newMember(BuildContext context, [Future<void> Function()? after]) async {
  final s = AppState.read(context);
  final m = await sheet<Object>(
    context,
    (_) => FormSheet(
      'Member baru',
      [
        ..._personal(),
        Field.pick('branchId', 'Cabang', {
          for (final b in s.branches) b['id']: '${b['name']}',
        }, value: s.branches.firstOrNull?['id']),
        const Field.text('referralCode', 'Kode ajakan teman', caps: TextCapitalization.characters),
        const Field.check('privacyAccepted', 'Member sudah membaca dan menyetujui pemberitahuan privasi'),
        const Field.check('health', 'Member mengizinkan data kondisi fisik disimpan'),
        Field.decimal('heightCm', 'Tinggi (cm)', show: (v) => v['health'] == true),
        Field.decimal('weightKg', 'Berat (kg)', show: (v) => v['health'] == true),
        Field.text('injury', 'Cedera atau kondisi khusus', show: (v) => v['health'] == true),
      ],
      (v) {
        final ok = v['health'] == true;
        final body = {
          for (final e in v.entries)
            if (e.value != null && !['health', 'heightCm', 'weightKg', 'injury'].contains(e.key)) e.key: e.value,
          'consents': {'health': ok},
          if (ok)
            'health': {
              for (final k in ['heightCm', 'weightKg', 'injury'])
                if (v[k] != null) k: v[k],
            },
        };
        return s.ask('POST', '/members', body);
      },
    ),
  );
  if (!context.mounted) return;
  if (m is Map) {
    toast(context, 'Member tersimpan. Buat tagihan pertama.');
    openMember(context, m['id'], after);
  }
}

/// Halaman penuh satu member untuk admin dan pemilik.
class MemberPage extends StatelessWidget {
  const MemberPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Member')),
    body: Loaded((s) => s.ask('GET', '/members/$id'), (context, d, reload) => _Detail(d, reload)),
  );
}

class _Detail extends StatelessWidget {
  const _Detail(this.d, this.reload);
  final Map d;
  final Future<void> Function() reload;
  String get _id => d['member']['id'];

  Future<void> _done(BuildContext context, Object? r, String text) async {
    if (!context.mounted) return;
    if (r != null) toast(context, text);
    await reload();
  }

  Future<void> _edit(BuildContext context) async {
    final s = AppState.read(context), old = d['member'] as Map, f = _personal(old);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet('Ubah data', f, (v) async {
        final change = {
          for (final x in f)
            if (v[x.key] != x.value) x.key: v[x.key],
        };
        return change.isEmpty ? true : await s.ask('PATCH', '/members/$_id', change);
      }),
    );
    if (context.mounted) await _done(context, r, 'Data member disimpan');
  }

  Future<void> _coach(BuildContext context) async {
    final s = AppState.read(context), l = await s.ask('GET', '/coaches') as List, now = d['coach'];
    if (!context.mounted) return;
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Coach pendamping',
        [
          Field.pick('coachId', 'Coach', {
            null: 'Tanpa coach',
            for (final c in l) c['id']: '${c['name']} · ${c['members']} member',
          }, value: l.any((c) => c['id'] == now?['id']) ? now['id'] : null),
        ],
        (v) => s.ask('PUT', '/members/$_id/coach', v),
        top: const [Muted('Coach hanya bisa melihat catatan latihan selama member mengizinkannya di aplikasi.')],
      ),
    );
    if (context.mounted) await _done(context, r, 'Coach disimpan');
  }

  Future<void> _referral(BuildContext context) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Kode ajakan',
        const [Field.text('code', 'Kode dari teman', required: true, caps: TextCapitalization.characters)],
        (v) => s.ask('POST', '/members/$_id/referral', v),
        top: const [Muted('Hanya bisa diisi sebelum pembayaran pertama.')],
      ),
    );
    if (context.mounted) await _done(context, r, 'Kode ajakan disimpan');
  }

  Future<void> _login(BuildContext context) async {
    final r = await sheet<Object>(context, (_) => _LoginSheet(d));
    if (!context.mounted) return;
    if (r is Map) return sheet<void>(context, (_) => TempPassword(r, '${d['member']['name']}')).then((_) => reload());
    await _done(context, r, 'Petunjuk login masuk antrean WhatsApp');
  }

  Future<void> _delete(BuildContext context) async {
    final s = AppState.read(context), nav = Navigator.of(context);
    if (!await confirm(
      context,
      'Hapus pendaftaran ini?',
      'Data ${d['member']['name']} dihapus dan tidak bisa dikembalikan.',
      yes: 'Hapus',
      danger: true,
    )) {
      return;
    }
    await s.ask('DELETE', '/members/$_id');
    if (context.mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final m = d['member'] as Map, ms = d['membership'] as Map, q = d['quota'] as Map, rw = d['rewards'] as Map;
    final inv = d['invoices'] as List, visits = d['visits'] as List, active = ms['active'] == true;
    final open = inv.any((i) => i['status'] == 'open' && ['membership', 'upgrade'].contains(i['kind']));
    return PageList(
      onRefresh: reload,
      children: [
        HeroCard(
          children: [
            Text('${m['name']}', style: context.text.headlineMedium?.copyWith(color: Colors.white)),
            Text('${m['code']} · ${m['phone']}'),
            Text(
              active
                  ? 'Aktif sampai ${tglIso(ms['until'])}, ${hariLagi(ms['until']).toLowerCase()}'
                  : ms['frozen'] == true
                  ? 'Sedang freeze sampai ${tglIso(ms['freeze']['ends'])}'
                  : m['status'] == 'registered'
                  ? 'Baru mendaftar, belum ada pembayaran'
                  : 'Membership tidak aktif',
            ),
            StatRow([
              ('${q['pt']}', 'sesi PT'),
              ('${q['class']}', 'kelas'),
              ('${q['free']}', 'sesi gratis'),
              (ang(rw['points']), 'poin'),
            ], onDark: true),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!open)
              FilledButton(
                onPressed: () async {
                  final r = await sellPackage(context, d);
                  if (context.mounted) await _done(context, r, 'Tagihan dibuat');
                },
                child: Text(active ? 'Perpanjang atau beli' : 'Buat tagihan'),
              ),
            OutlinedButton.icon(
              onPressed: () => openWhatsApp(context, m['phone'], 'Halo ${'${m['name']}'.split(' ').first}, '),
              icon: const Icon(Icons.chat_outlined),
              label: const Text('WhatsApp'),
            ),
            if (m['status'] == 'joined')
              OutlinedButton(
                onPressed: () => _login(context),
                child: Text(m['account_id'] == null ? 'Buat login' : 'Reset login'),
              ),
          ],
        ),
        Panel(
          title: 'Tagihan dan pembayaran',
          children: [
            Lines([
              for (final i in inv) InvoiceLine(i, (r, text) => _done(context, r, text)),
            ], empty: 'Belum ada tagihan.'),
          ],
        ),
        Panel(
          title: 'Masa aktif',
          children: [
            Lines([
              for (final p in ms['periods'])
                Line('${tglIso(p['start'])} – ${tglIso(p['ends'])}', '${p['days']} hari, nilai ${rp(p['value'])}'),
            ], empty: 'Belum ada masa aktif yang berjalan.'),
            if (m['status'] == 'joined')
              Line(
                'Freeze',
                ms['freeze'] == null ? 'Tidak ada yang dijadwalkan' : freezeText(ms['freeze']),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => MemberFreezes(_id, '${m['name']}', active: ms['until'] != null),
                    ),
                  );
                  await reload();
                },
              ),
          ],
        ),
        Panel(
          title: 'Pendampingan',
          children: [
            Line(
              '${d['coach']?['name'] ?? 'Belum ada coach'}',
              'Coach pendamping',
              leading: const Icon(Icons.sports_gymnastics),
              trailing: _Link(d['coach'] == null ? 'Pilih' : 'Ganti', () => _coach(context)),
            ),
            if (rw['referredBy'] case final r?)
              Line(
                'Diajak ${r['name']}',
                const {
                  'pending': 'Poin keluar setelah pembayaran pertama lunas',
                  'rewarded': 'Poin sudah diberikan',
                  'cancelled': 'Poin dibatalkan karena pembayarannya dikembalikan',
                }[r['status']]!,
              ),
            if (rw['canRefer'] == true)
              Line(
                'Kode ajakan',
                rw['referredBy'] == null ? 'Belum diisi' : 'Bisa diganti sebelum pembayaran pertama',
                trailing: _Link('Isi', () => _referral(context)),
              ),
          ],
        ),
        Panel(
          title: 'Kunjungan',
          children: [
            Lines([
              for (final v in visits.take(10))
                Line(
                  tgl(DateTime.parse(v['in_at']).toLocal(), year: true),
                  '${v['branch']} · ${jam(DateTime.parse(v['in_at']).toLocal())} – ${v['out_at'] == null ? 'sekarang' : jam(DateTime.parse(v['out_at']).toLocal())}${v['estimated'] == true ? ', perkiraan' : ''}',
                ),
            ], empty: 'Belum ada kunjungan.'),
          ],
        ),
        Panel(
          title: 'Data diri',
          action: _Link('Ubah', () => _edit(context)),
          children: [
            Lines([
              for (final (l, v) in [
                ('Email', m['email']),
                ('Tanggal lahir', m['born'] == null ? null : tglIso(m['born'])),
                ('Jenis kelamin', const {'P': 'Perempuan', 'L': 'Laki-laki'}[m['sex']]),
                ('Alamat', m['address']),
                (
                  'Kontak darurat',
                  m['emergency_name'] == null && m['emergency_phone'] == null
                      ? null
                      : [m['emergency_name'], m['emergency_phone']].nonNulls.join(', '),
                ),
                if (m['guardian_name'] != null) ('Orang tua atau wali', m['guardian_name']),
              ])
                Line(l, '${v ?? 'Belum diisi'}'),
            ]),
          ],
        ),
        if (m['status'] == 'registered' && inv.isEmpty)
          BusyButton('Hapus pendaftaran', () => _delete(context), outlined: true),
      ],
    );
  }
}

class _Link extends StatefulWidget {
  const _Link(this.label, this.go);
  final String label;
  final Future<void> Function() go;
  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: _busy
        ? null
        : () async {
            setState(() => _busy = true);
            try {
              await widget.go();
            } catch (e) {
              if (context.mounted) toast(context, '$e');
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
    child: Text(widget.label),
  );
}

class _LoginSheet extends StatelessWidget {
  const _LoginSheet(this.d);
  final Map d;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), m = d['member'], wa = d['wa'] as Map, l = wa['last'];
    Future<void> temp() async {
      final ok = await confirm(
        context,
        'Buat password sementara?',
        'Login lama member langsung keluar, dan foto perkembangannya terkunci sampai PIN foto dimasukkan.',
        yes: 'Buat',
      );
      if (!ok) return;
      final r = await s.ask('POST', '/members/${m['id']}/login');
      if (context.mounted) Navigator.pop(context, r);
    }

    return SheetBody('Login ${m['name']}', [
      if (wa['on'] == true) ...[
        Text('Kirim petunjuk ke ${m['phone']}. Member menerima kode di WhatsApp, lalu membuat password sendiri.'),
        Pill(
          l == null
              ? 'Belum pernah dikirim'
              : switch (l['status']) {
                  'sent' => 'Terkirim ${tgl(DateTime.parse(l['sentAt']).toLocal())}',
                  'failed' => 'Gagal terkirim',
                  _ => 'Dalam antrean',
                },
          l == null || l['status'] == 'failed'
              ? Mood.bad
              : l['status'] == 'sent'
              ? Mood.good
              : Mood.warn,
        ),
        if (l?['error'] != null) Muted('${l['error']}'),
        BusyButton('Kirim petunjuk login', () async {
          await s.ask('POST', '/members/${m['id']}/invite');
          if (context.mounted) Navigator.pop(context, true);
        }),
        const Muted('Pakai password sementara hanya bila WhatsApp member tidak bisa dipakai.'),
      ] else
        const Text('Password sementara hanya tampil sekali. Member wajib menggantinya saat login pertama.'),
      BusyButton('Buat password sementara', temp, outlined: wa['on'] == true),
    ]);
  }
}

/// Password sementara hanya tampil sekali dan tidak disimpan di ponsel.
class TempPassword extends StatelessWidget {
  const TempPassword(this.r, this.name, {super.key});
  final Map r;
  final String name;
  @override
  Widget build(BuildContext context) => SheetBody('Berikan ke $name', [
    for (final (l, v) in [('Username', r['username']), ('Password sementara', r['temporaryPassword'])])
      Panel(
        children: [
          Muted(l),
          SelectableText('$v', style: context.text.headlineSmall),
          TextButton.icon(
            onPressed: () => Clipboard.setData(ClipboardData(text: '$v')),
            icon: const Icon(Icons.copy, size: 18),
            label: Text('Salin ${l.toLowerCase()}'),
          ),
        ],
      ),
    Muted(
      'Berlaku sampai ${tgl(DateTime.parse(r['expiresAt']).toLocal(), year: true)} dan wajib diganti saat login pertama. Setelah lembar ini ditutup, password tidak bisa dilihat lagi.',
    ),
  ]);
}

class RegistrationsScreen extends StatefulWidget {
  const RegistrationsScreen({super.key});
  @override
  State<RegistrationsScreen> createState() => _RegistrationsScreenState();
}

class _RegistrationsScreenState extends State<RegistrationsScreen> {
  int _offset = 0;
  @override
  Widget build(
    BuildContext context,
  ) => Loaded(key: ValueKey(_offset), (s) => s.ask('GET', '/registrations?offset=$_offset'), (context, d, reload) {
    final rows = d['rows'] as List, total = d['total'] as int;
    return PageList(
      onRefresh: reload,
      children: [
        Muted('$total menunggu. Hubungi, lengkapi datanya, lalu buat tagihan pertama.'),
        if (rows.isEmpty) const Muted('Tidak ada pendaftaran yang menunggu.'),
        for (final x in rows)
          Panel(
            children: [
              PersonLine(
                '${x['name']}',
                '${x['phone']}\n${x['branch']} · ${tgl(DateTime.parse(x['at']).toLocal(), year: true)}',
                pills: [
                  if (x['again'] == true)
                    Pill(
                      x['again_branch'] == null || x['again_branch'] == x['branch']
                          ? 'Mendaftar lagi'
                          : 'Mendaftar lagi, memilih ${x['again_branch']}',
                      Mood.warn,
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => openMember(context, x['id'], reload),
                    child: Text(x['status'] == 'registered' ? 'Lengkapi' : 'Buka'),
                  ),
                  OutlinedButton(
                    onPressed: () => openWhatsApp(
                      context,
                      x['phone'],
                      'Halo ${'${x['name']}'.split(' ').first}, terima kasih sudah mendaftar di ${AppState.read(context).me['gym']['name']}.',
                    ),
                    child: const Text('WhatsApp'),
                  ),
                  if (x['again'] == true)
                    BusyButton('Selesai', () async {
                      await AppState.read(context).ask('POST', '/registrations/${x['id']}/done');
                      await reload();
                    }, outlined: true),
                ],
              ),
            ],
          ),
        if (_offset > 0 || _offset + rows.length < total)
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _offset == 0 ? null : () => setState(() => _offset -= 50),
                  child: const Text('Sebelumnya'),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: _offset + rows.length >= total ? null : () => setState(() => _offset += 50),
                  child: const Text('Berikutnya'),
                ),
              ),
            ],
          ),
      ],
    );
  });
}

class ExpiringScreen extends StatelessWidget {
  const ExpiringScreen({super.key});
  @override
  Widget build(BuildContext context) => Loaded((s) => s.ask('GET', '/expiring'), (context, d, reload) {
    final gym = AppState.of(context).me['gym']['name'];
    return PageList(
      onRefresh: reload,
      children: [
        const Muted('Habis dalam 7 hari ke depan atau baru habis 14 hari terakhir, dan belum memperpanjang.'),
        if ((d as List).isEmpty) const Muted('Tidak ada. Semua membership masih panjang.'),
        for (final x in d)
          Panel(
            children: [
              PersonLine(
                '${x['name']}',
                '${x['branch']} · sampai ${tglIso(x['until'])}',
                pills: [
                  Pill(hariLagi(x['until']), daysBetween(now(), DateTime.parse(x['until'])) < 0 ? Mood.bad : Mood.warn),
                  if (x['owing'] == true) const Pill('Tagihan sudah dibuat'),
                ],
                onTap: () => openMember(context, x['id'], reload),
              ),
              OutlinedButton.icon(
                onPressed: () => openWhatsApp(
                  context,
                  x['phone'],
                  'Halo ${'${x['name']}'.split(' ').first}, membership Anda di $gym berlaku sampai ${tglIso(x['until'])}. Perpanjang dari aplikasi, menu Profil, atau di meja depan.',
                ),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Ingatkan lewat WhatsApp'),
              ),
            ],
          ),
      ],
    );
  });
}
