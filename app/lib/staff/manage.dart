import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/widgets.dart';
import 'common.dart';
import 'members.dart';

/// Nama alat sama dengan daftar di server.
const tools = [
  ...['Barbell', 'Dumbbell', 'Kettlebell', 'Cable machine', 'Smith machine', 'Leg press', 'Lat pulldown'],
  ...['Chest press', 'Treadmill', 'Sepeda statis', 'Rowing machine', 'Elliptical'],
];

class EquipmentScreen extends StatefulWidget {
  const EquipmentScreen({super.key});
  @override
  State<EquipmentScreen> createState() => _EquipmentScreenState();
}

class _EquipmentScreenState extends State<EquipmentScreen> {
  late String? _branch = AppState.read(context).branches.firstOrNull?['id'];
  @override
  Widget build(BuildContext context) => Loaded((s) => s.ask('GET', '/equipment'), (context, d, reload) {
    final s = AppState.of(context);
    String of(String t) =>
        (d as List).where((x) => x['branchId'] == _branch && x['equipment'] == t).firstOrNull?['status'] ?? 'ada';
    return PageList(
      onRefresh: reload,
      children: [
        const Muted('Saran latihan member menyesuaikan dengan alat yang tersedia di cabangnya.'),
        if (s.branches.length > 1)
          Pick(
            'Cabang',
            {for (final b in s.branches) b['id'] as String: '${b['name']}'},
            _branch!,
            (v) => setState(() => _branch = v),
          ),
        Panel(
          children: [
            Lines([
              for (final t in tools)
                Pick<String>(
                  key: ValueKey('$_branch-$t-${of(t)}'),
                  t,
                  const {'ada': 'Tersedia', 'perbaikan': 'Sedang diperbaiki', 'tidak_ada': 'Tidak ada'},
                  of(t),
                  (v) async {
                    try {
                      await s.ask('PUT', '/branches/$_branch/equipment', {'equipment': t, 'status': v});
                      if (context.mounted) toast(context, '$t disimpan');
                    } on ApiError catch (e) {
                      if (context.mounted) toast(context, e.message);
                    }
                    await reload();
                  },
                ),
            ]),
          ],
        ),
      ],
    );
  });
}

class TeamScreen extends StatelessWidget {
  const TeamScreen({super.key});

  Future<void> _add(BuildContext context, Future<void> Function() reload) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Karyawan baru',
        [
          const Field.text('name', 'Nama lengkap', required: true, caps: TextCapitalization.words),
          const Field.text('username', 'Username', required: true, help: 'Huruf kecil, angka, titik, atau strip'),
          const Field.pick('role', 'Peran', {'trainer': 'Coach', 'admin': 'Admin'}, value: 'trainer'),
          for (final b in s.branches) Field.check('b:${b['id']}', '${b['name']}'),
        ],
        (v) {
          final b = [
            for (final e in v.entries)
              if (e.key.startsWith('b:') && e.value == true) e.key.substring(2),
          ];
          if (b.isEmpty) throw ApiError('invalid', 'Pilih minimal satu cabang.');
          return s.ask('POST', '/staff', {
            'name': v['name'],
            'username': '${v['username']}'.toLowerCase(),
            'role': v['role'],
            'branchIds': b,
          });
        },
      ),
    );
    if (r is! Map || !context.mounted) return;
    await sheet<void>(context, (_) => TempPassword(r, 'karyawan baru'));
    await reload();
  }

  Future<void> _manage(BuildContext context, Map x, Future<void> Function() reload) async {
    final s = AppState.read(context), active = x['active'] == true;
    final r = await sheet<Object>(
      context,
      (c) => SheetBody('${x['name']}', [
        Muted('${x['username']} · ${(x['branches'] as List).join(', ')}'),
        BusyButton('Buat ulang password', () async {
          if (!await confirm(
            c,
            'Buat ulang password?',
            '${x['name']} langsung keluar dari semua perangkat.',
            yes: 'Buat ulang',
          )) {
            return;
          }
          final r = await s.ask('PATCH', '/staff/${x['id']}', {'resetPassword': true});
          if (c.mounted) Navigator.pop(c, r);
        }, outlined: true),
        BusyButton(active ? 'Nonaktifkan akun' : 'Aktifkan lagi', () async {
          if (active &&
              !await confirm(
                c,
                'Nonaktifkan akun ini?',
                '${x['name']} langsung keluar dan tidak bisa login. Catatannya tetap ada.',
                yes: 'Nonaktifkan',
                danger: true,
              )) {
            return;
          }
          final r = await s.ask('PATCH', '/staff/${x['id']}', {'active': !active});
          if (c.mounted) Navigator.pop(c, r['schedule'] is int && r['schedule'] > 0 ? r['schedule'] : true);
        }, outlined: true),
      ]),
    );
    if (r == null || !context.mounted) return;
    if (r is int) {
      await sheet<void>(
        context,
        (c) => SheetBody('Masih ada jadwal', [
          Note(
            '${x['name']} sudah nonaktif, tetapi masih punya $r jadwal mendatang. Ganti coach atau batalkan di Kalender.',
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Mengerti')),
        ]),
      );
    }
    if (!context.mounted) return;
    if (r is Map) await sheet<void>(context, (_) => TempPassword(r, '${x['name']}'));
    await reload();
  }

  @override
  Widget build(BuildContext context) => Loaded(
    (s) => s.ask('GET', '/staff'),
    (context, d, reload) => PageList(
      onRefresh: reload,
      children: [
        FilledButton.icon(
          onPressed: () => _add(context, reload),
          icon: const Icon(Icons.add),
          label: const Text('Karyawan baru'),
        ),
        for (final (role, title) in const [('trainer', 'Coach'), ('admin', 'Admin')])
          Panel(
            title: title,
            children: [
              Lines([
                for (final x in (d as List).where((x) => x['role'] == role))
                  PersonLine(
                    '${x['name']}',
                    (x['branches'] as List).join(', '),
                    pills: [if (x['active'] != true) const Pill('Nonaktif', Mood.bad)],
                    onTap: () => _manage(context, x, reload),
                  ),
              ], empty: 'Belum ada.'),
            ],
          ),
      ],
    ),
  );
}

const _rules = {
  'Jadwal dan absensi': {
    'cancelHours': 'Batas batal (jam)',
    'swapPerMonth': 'Maksimal tukar hari per bulan',
    'quotaReturnDays': 'Masa berlaku kuota kembali (hari)',
    'bookAheadDays': 'Pemesanan dibuka berapa hari sebelumnya',
    'sessionMinutes': 'Lama sesi PT (menit)',
    'freeCommission': 'Komisi sesi gratis (%)',
    'radius': 'Radius absensi (meter)',
  },
  'Freeze': {
    'freezeMinDays': 'Minimal sekali freeze (hari)',
    'freezeMaxDays': 'Maksimal sekali freeze (hari)',
    'freezeDaysPerYear': 'Maksimal per tahun (hari)',
    'freezeAheadDays': 'Diajukan paling awal (hari sebelumnya)',
  },
  'Poin dan streak': {
    'pointVisit': 'Poin per hari kunjungan',
    'streakDays': 'Hari kunjungan minimal per minggu',
    'streakWeeks': 'Bonus streak setiap berapa minggu',
    'pointStreak': 'Poin bonus streak',
    'pointReferral': 'Poin mengajak teman',
    'pointDays': 'Masa berlaku poin (hari)',
  },
  'Batas pemakaian': {
    'scanPerDay': 'Scan makanan per member per hari',
    'scanPerMonth': 'Scan makanan se-gym per bulan',
    'photoMax': 'Maksimal foto per member',
    'otpPerDay': 'Maksimal kode WhatsApp se-gym per hari',
  },
};

Iterable<String> get staffRules => _rules.values.expand((g) => g.keys);

class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});
  static const _class = {'quota': 'Memakai kuota kelas', 'free': 'Gratis selama membership aktif'};
  static const _credit = {'per_day': 'Dihitung per hari', 'none': 'Tidak dihitung'};

  /// Hanya yang diubah yang dikirim, supaya perubahan dari tempat lain tidak kembali ke angka lama.
  Future<void> _edit(BuildContext context, String title, List<Field> fields, Future<void> Function() reload) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(title, fields, (v) async {
        final change = {
          for (final f in fields)
            if (v[f.key] != f.value) f.key: v[f.key],
        };
        return change.isEmpty ? true : await s.ask('PATCH', '/rules', change);
      }),
    );
    if (!context.mounted) return;
    if (r != null) toast(context, 'Aturan disimpan');
    await reload();
  }

  @override
  Widget build(BuildContext context) => Loaded((s) => s.ask('GET', '/me'), (context, d, reload) {
    final r = d['gym']['rules'] as Map;
    return PageList(
      onRefresh: reload,
      children: [
        const Muted('Perubahan berlaku untuk kejadian berikutnya, bukan yang sudah tercatat.'),
        for (final g in _rules.entries)
          Panel(
            title: g.key,
            onTap: () => _edit(context, g.key, [
              for (final e in g.value.entries) Field.count(e.key, e.value, value: r[e.key], required: true),
            ], reload),
            action: const Icon(Icons.edit_outlined, size: 20),
            children: [
              Lines([for (final e in g.value.entries) _Rule(e.value, '${r[e.key] ?? '-'}')]),
            ],
          ),
        Panel(
          title: 'Kelas',
          onTap: () =>
              _edit(context, 'Kelas', [Field.pick('classQuota', 'Ikut kelas', _class, value: r['classQuota'])], reload),
          action: const Icon(Icons.edit_outlined, size: 20),
          children: [_Rule('Ikut kelas', _class[r['classQuota']] ?? '-')],
        ),
        Panel(
          title: 'Upgrade paket',
          onTap: () => _edit(context, 'Upgrade paket', [
            Field.pick('upgradeCredit', 'Sisa nilai paket lama', _credit, value: r['upgradeCredit']),
          ], reload),
          action: const Icon(Icons.edit_outlined, size: 20),
          children: [_Rule('Sisa nilai paket lama', _credit[r['upgradeCredit']] ?? '-')],
        ),
      ],
    );
  });
}

class _Rule extends StatelessWidget {
  const _Rule(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      Expanded(child: Text(label)),
      Text(value, style: Theme.of(context).textTheme.titleSmall),
    ],
  );
}
