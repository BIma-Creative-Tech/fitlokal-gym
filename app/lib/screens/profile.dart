import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'account.dart';
import 'freeze.dart';
import 'notices.dart';
import 'quiz.dart';
import 'register.dart';
import 'rewards.dart';
import 'health.dart';

const consentTexts = {
  'health': ('Kondisi badan dan makan', 'Energi, tidur, nyeri, berat, ukuran badan, dan catatan makan'),
  'photo': ('Foto perkembangan', 'Disimpan terenkripsi di server dan dilindungi PIN Anda'),
  'scan_ai': ('Scan makanan dengan AI', 'Foto makanan dikirim ke layanan AI dan tidak disimpan'),
  'trainer': ('Coach boleh melihat latihan', 'Hanya coach yang mendampingi Anda. Catatan makan dan foto tidak ikut'),
  'promo': ('Promosi lewat WhatsApp dan email', 'Tagihan dan jadwal tetap dikirim'),
};

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});
  static const _status = {
    'open': ('Belum lunas', Mood.warn),
    'paid': ('Lunas', Mood.good),
    'void': ('Dibatalkan', Mood.plain),
    'refunded': ('Dikembalikan', Mood.bad),
  };
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), m = s.member, ms = s.membership, periods = [...ms['periods'] as List];
    final t = isoDay(now());
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: PageList(
        onRefresh: s.refresh,
        children: [
          Panel(
            children: [
              Line(
                '${m['name'] ?? ''}',
                '${m['code'] ?? ''} · ${s.branchName}',
                leading: CircleAvatar(
                  radius: 26,
                  backgroundColor: context.tone.hero,
                  child: Text(
                    '${m['name'] ?? '?'}'.substring(0, 1),
                    style: context.text.headlineSmall?.copyWith(color: Colors.white),
                  ),
                ),
                trailing: Pill(
                  ms['active'] == true
                      ? 'Aktif'
                      : ms['frozen'] == true
                      ? 'Freeze'
                      : 'Tidak aktif',
                  ms['active'] == true ? Mood.good : Mood.warn,
                ),
              ),
            ],
          ),
          if (s.my['coach'] case final c?)
            Panel(
              children: [
                Line(
                  'Coach ${'${c['name']}'.replaceFirst(RegExp('^Coach '), '')}',
                  s.consent('trainer')
                      ? 'Bisa melihat latihan Anda dan menyusun program'
                      : 'Belum bisa melihat latihan Anda. Izinkan di bagian Izin data pribadi.',
                  leading: const Icon(Icons.sports_gymnastics),
                ),
              ],
            ),
          if (s.rewards case final r?)
            Panel(
              onTap: () => openRewards(context),
              children: [
                Line('Reward dan ajak teman', '${ang(r['points'])} poin', trailing: const Icon(Icons.chevron_right)),
              ],
            ),
          Panel(
            title: 'Membership',
            children: [
              Lines([
                for (final p in periods.reversed)
                  Line(
                    '${tglIso(p['start'])} – ${tglIso(p['ends'])}',
                    'Semua cabang',
                    trailing: Pill(
                      (p['start'] as String).compareTo(t) > 0 ? 'Berikutnya' : 'Berjalan',
                      (p['start'] as String).compareTo(t) > 0 ? Mood.plain : Mood.good,
                    ),
                  ),
              ], empty: 'Belum ada membership aktif.'),
              FilledButton(
                onPressed: () => sheet(context, (_) => const RenewSheet()),
                child: const Text('Perpanjang atau bayar sekaligus'),
              ),
              Line(
                'Freeze membership',
                switch (ms['freeze']) {
                  final Map f => '${f['now'] == true ? 'Sedang freeze' : 'Dijadwalkan'}, ${freezeText(f)}',
                  _ => 'Bekukan sementara saat sakit atau bepergian',
                },
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FreezeScreen())),
              ),
            ],
          ),
          Panel(
            title: 'Tagihan dan pembayaran',
            children: [
              Lines([
                for (final i in s.invoices)
                  Line(
                    '${i['snapshot']['name']}',
                    '${i['number']} · ${rp(i['amount'])}${i['status'] == 'open' ? ' · jatuh tempo ${tglIso(i['due_on'])}' : ''}',
                    trailing: Pill(_status[i['status']]!.$1, _status[i['status']]!.$2),
                  ),
              ], empty: 'Belum ada tagihan.'),
            ],
          ),
          Panel(
            title: 'Riwayat kunjungan',
            children: [
              Lines([
                for (final v in s.visits.take(8))
                  Line(
                    tgl(DateTime.parse(v['in_at']).toLocal(), year: true),
                    '${v['branch']} · ${jam(DateTime.parse(v['in_at']).toLocal())}${v['out_at'] == null ? '' : ' – ${jam(DateTime.parse(v['out_at']).toLocal())}'}${v['estimated'] == true ? ', perkiraan' : ''}',
                  ),
              ], empty: 'Belum ada kunjungan.'),
            ],
          ),
          Panel(
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const QuizScreen())),
            children: [
              Line(
                'Pertanyaan awal',
                s.prefs.quizOn == null
                    ? '10 pertanyaan untuk menyusun latihan dan target'
                    : 'Dijawab ${tglIso(s.prefs.quizOn)}. Ulangi bila tujuan Anda berubah.',
                trailing: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Panel(
            onTap: () => openReminders(context),
            children: [
              Line(
                'Pengingat',
                !s.alertsAllowed
                    ? 'Notifikasi belum diizinkan, jadi pengingat tidak muncul'
                    : s.prefs.remind.workout == null
                    ? 'Jadwal latihan, masa aktif, dan waktu istirahat'
                    : 'Latihan pukul ${s.prefs.remind.workout!.replaceAll(':', '.')}',
                trailing: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const HealthPanel(),
          Panel(
            title: 'Izin data pribadi',
            children: [
              for (final e in consentTexts.entries) ConsentSwitch(e.key, e.value.$1, e.value.$2),
              const Muted('Mencabut izin kondisi badan atau foto akan menghapus semua datanya.'),
              TextButton(
                onPressed: () => sheet(context, (_) => const SheetBody('Pemberitahuan privasi', [PrivacyNotice()])),
                child: const Text('Baca pemberitahuan privasi'),
              ),
            ],
          ),
          Panel(
            title: 'Akun',
            children: [
              Line('${m['phone'] ?? ''}', '${m['email'] ?? 'Email belum diisi'}'),
              if (s.store!.pending > 0)
                Line(
                  '${s.store!.pending} catatan belum terkirim',
                  'Terkirim otomatis saat ada koneksi',
                  trailing: TextButton(onPressed: s.syncNow, child: const Text('Kirim')),
                ),
              for (final d in s.store!.failed) Note('Satu catatan ditolak server: ${d.error}'),
              if (s.store!.failed.isNotEmpty) BusyButton('Kirim ulang', s.retryFailed, outlined: true),
              OutlinedButton(
                onPressed: () => sheet(context, (_) => const PasswordForm()),
                child: const Text('Ganti password'),
              ),
              BusyButton('Keluar', () async {
                await s.syncNow();
                // Foto dikirim dulu, tetapi koneksi yang lambat tidak menahan member untuk keluar.
                if (s.consent('photo')) {
                  await s.photoStore?.push().timeout(const Duration(seconds: 20), onTimeout: () {});
                }
                final n = (s.store?.unsaved ?? 0) + (await s.photoStore?.pending() ?? 0);
                if (!context.mounted) return;
                final ok = await confirm(
                  context,
                  'Keluar dari aplikasi?',
                  n > 0 || s.active != null
                      ? '${n > 0 ? '$n catatan, foto, atau penghapusan foto belum tersimpan di server' : 'Latihan yang sedang berjalan belum disimpan'} dan akan hilang dari ponsel ini.'
                      : 'Semua catatan dan foto sudah tersimpan di server.',
                  yes: 'Keluar',
                  danger: n > 0 || s.active != null,
                );
                if (ok) await s.logout();
              }, outlined: true),
            ],
          ),
        ],
      ),
    );
  }
}

class ConsentSwitch extends StatefulWidget {
  const ConsentSwitch(this.kind, this.title, this.sub, {super.key});
  final String kind, title, sub;
  @override
  State<ConsentSwitch> createState() => _ConsentSwitchState();
}

class _ConsentSwitchState extends State<ConsentSwitch> {
  bool _busy = false;
  Future<void> _set(bool v) async {
    final s = AppState.of(context);
    if (const ['health', 'photo'].contains(widget.kind) && !v) {
      final ok = await confirm(
        context,
        'Cabut izin?',
        widget.kind == 'photo'
            ? 'Semua foto perkembangan Anda dihapus dari server dan ponsel. Ini tidak bisa dibatalkan.'
            : 'Catatan kondisi, berat, ukuran badan, dan makan Anda dihapus dari server dan ponsel. Ini tidak bisa dibatalkan.',
        yes: 'Cabut dan hapus',
        danger: true,
      );
      if (!ok) return;
    }
    setState(() => _busy = true);
    try {
      await s.setConsent(widget.kind, v);
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(widget.title, style: context.text.titleSmall),
    subtitle: Text(widget.sub, style: context.text.bodySmall),
    value: AppState.of(context).consent(widget.kind),
    onChanged: _busy ? null : _set,
  );
}

class RenewSheet extends StatefulWidget {
  const RenewSheet({super.key});
  @override
  State<RenewSheet> createState() => _RenewSheetState();
}

class _RenewSheetState extends State<RenewSheet> {
  String? _id;
  int _qty = 1;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), l = s.packages.where((p) => p['kind'] == 'membership').toList();
    if (l.isEmpty) return const SheetBody('Perpanjang membership', [Muted('Belum ada paket yang dijual.')]);
    final p = l.where((p) => p['id'] == _id).firstOrNull ?? l.first, months = (p['months'] as int) * _qty;
    return SheetBody('Perpanjang membership', [
      RadioGroup<String>(
        groupValue: p['id'] as String,
        onChanged: (v) => setState(() => _id = v),
        child: Column(
          children: [
            for (final x in l)
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: x['id'],
                title: Text('${x['name']}', style: context.text.titleSmall),
                subtitle: Text(
                  '${rp(x['price'])} · ${x['class_sessions']} kelas · ${rp((x['price'] / x['months']).round())} per bulan',
                  style: context.text.bodySmall,
                ),
              ),
          ],
        ),
      ),
      const Muted('Bayar berapa kali masa paket sekaligus'),
      Choice(
        {
          for (final q in [1, 2, 3, 6, 12]) q: '$q×',
        },
        _qty,
        (v) => setState(() => _qty = v),
      ),
      Panel(
        children: [
          StatRow([(rp(p['price'] * _qty), 'total'), ('$months bulan', 'masa aktif tambahan')]),
          const Muted(
            'Masa aktif baru ditambahkan setelah masa aktif sekarang. Uang membership tidak dikembalikan, kecuali salah bayar.',
          ),
        ],
      ),
      BusyButton('Buat tagihan', () async {
        await s.api.call('POST', '/my/invoices', {'packageId': p['id'], 'qty': _qty});
        await s.refresh();
        if (!context.mounted) return;
        Navigator.pop(context);
        toast(context, 'Tagihan dibuat. Bayar di meja depan untuk mengaktifkan.');
      }),
    ]);
  }
}
