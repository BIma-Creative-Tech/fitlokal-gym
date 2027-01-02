import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'common.dart';
import 'members.dart';

const _status = {
  'open': ('Belum lunas', Mood.warn),
  'paid': ('Lunas', Mood.good),
  'void': ('Dibatalkan', Mood.plain),
  'refunded': ('Dikembalikan', Mood.bad),
};
const reasons = {'wrong_amount': 'Salah nominal', 'wrong_package': 'Salah paket', 'paid_twice': 'Terbayar dua kali'};

Future<Object?> sellPackage(BuildContext context, Map d) async {
  final s = AppState.read(context), active = d['membership']['active'] == true;
  return sheet<Object>(
    context,
    (_) => Loaded.box((s) => s.ask('GET', '/packages'), (context, l, _) {
      final ok = [
        for (final p in l as List)
          if (p['active'] != false && (active || p['kind'] == 'membership')) p,
      ];
      if (ok.isEmpty) return const SheetBody('Buat tagihan', [Muted('Belum ada paket yang dijual.')]);
      bool member(Map v) => ok.firstWhere((p) => p['id'] == v['packageId'])['kind'] == 'membership';
      return FormSheet(
        'Buat tagihan',
        [
          Field.pick('packageId', 'Paket', {
            for (final p in ok) p['id']: '${p['name']} · ${rp(p['price'])}',
          }, value: ok.first['id']),
          Field.pick(
            'qty',
            'Bayar berapa kali masa paket',
            {
              for (final n in [1, 2, 3, 6, 12]) '$n': '$n×',
            },
            value: '1',
            show: member,
          ),
          if (active)
            Field.check(
              'upgrade',
              'Ganti paket sekarang',
              help: 'Sisa nilai paket lama dipotong dari harga paket baru',
              show: member,
            ),
        ],
        (v) {
          return s.ask('POST', '/members/${d['member']['id']}/invoices', {
            'packageId': v['packageId'],
            'qty': int.parse(v['qty'] ?? '1'),
            'upgrade': v['upgrade'] == true,
          });
        },
        yes: 'Buat tagihan',
      );
    }),
  );
}

/// Satu tagihan dengan pilihan terima bayar, batalkan, dan salah bayar.
class InvoiceLine extends StatelessWidget {
  const InvoiceLine(this.i, this.onDone, {super.key});
  final Map i;

  /// Dipanggil setiap lembar tertutup, juga tanpa hasil, karena server bisa sudah mencatatnya.
  final Future<void> Function(Object? r, String text) onDone;
  num get _paid => i['paid'] ?? 0;
  num get _left => i['amount'] - _paid;

  Future<void> _pay(BuildContext context) async {
    final r = await takePayment(context, i['id'], '${i['snapshot']['name']}', _paid, _left);
    await onDone(
      r,
      r is Map && r['duplicate'] == true
          ? 'Pembayaran ini sudah tercatat sebelumnya'
          : r is Map && r['invoice']['status'] == 'paid'
          ? 'Lunas, paket sudah aktif'
          : 'Pembayaran sebagian dicatat',
    );
  }

  Future<void> _void(BuildContext context) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Batalkan ${i['number']}',
        const [Field.text('reason', 'Alasan', required: true, min: 5, caps: TextCapitalization.sentences)],
        (v) => s.ask('POST', '/invoices/${i['id']}/void', v),
        yes: 'Batalkan tagihan',
      ),
    );
    await onDone(r, 'Tagihan dibatalkan');
  }

  Future<void> _refund(BuildContext context) async {
    final s = AppState.read(context), key = s.moneyKey('lebih|${i['id']}'), paid = i['status'] == 'paid';
    bool extra(Map v) => paid && v['reason'] != 'wrong_package';
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Ajukan pengembalian',
        [
          const Field.pick('reason', 'Alasan', reasons, value: 'wrong_amount'),
          if (paid) ...[
            Field.count('amount', 'Kelebihan uang yang diterima', show: extra, help: 'Kosongkan bila sudah dicatat'),
            Field.pick('method', 'Diterima lewat', methods, value: 'cash', show: extra),
            Field.text('reference', 'Nomor referensi', show: (v) => extra(v) && v['method'] != 'cash'),
          ],
          const Field.text('note', 'Penjelasan dan bukti', required: true, min: 5, caps: TextCapitalization.sentences),
        ],
        (v) => s.ask('POST', '/invoices/${i['id']}/refund', {
          'reason': v['reason'],
          'note': v['note'],
          if (v['amount'] != null)
            'excess': {'amount': v['amount'], 'method': v['method'], 'reference': ?v['reference'], 'key': key},
        }),
        yes: 'Ajukan ke pemilik',
        top: [
          Muted(
            paid
                ? 'Hanya untuk salah bayar. Salah paket mengembalikan ${rp(_paid)} dan membatalkan paketnya. Alasan lain hanya mengembalikan kelebihannya.'
                : 'Hanya untuk salah bayar. ${rp(_paid)} dikembalikan dan tagihan dibatalkan.',
          ),
        ],
      ),
    );
    if (r != null) s.moneyDone('lebih|${i['id']}');
    await onDone(r, 'Diajukan ke pemilik');
  }

  @override
  Widget build(BuildContext context) {
    final st = _status[i['status']]!, open = i['status'] == 'open';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Line(
          '${i['snapshot']['name']}${(i['qty'] ?? 1) > 1 ? ' × ${i['qty']}' : ''}',
          '${i['number']} · ${rp(i['amount'])}${(i['credit'] ?? 0) > 0 ? ', sisa nilai ${rp(i['credit'])}' : ''}${open && _paid > 0 ? '\nSudah dibayar ${rp(_paid)}, sisa ${rp(_left)}' : ''}',
          trailing: Pill(st.$1, st.$2),
        ),
        Wrap(
          spacing: 8,
          children: [
            if (open) FilledButton(onPressed: () => _pay(context), child: const Text('Terima bayar')),
            if (open && _paid == 0) TextButton(onPressed: () => _void(context), child: const Text('Batalkan')),
            if (_paid > 0 && ['open', 'paid'].contains(i['status']))
              TextButton(onPressed: () => _refund(context), child: const Text('Salah bayar')),
          ],
        ),
      ],
    );
  }
}

/// Kuncinya mengikuti tagihan dan jumlah yang sudah dibayar. Lembar yang dibuka lagi setelah jawaban server hilang
/// memakai kunci yang sama, sampai halaman menampilkan pembayaran itu.
Future<Object?> takePayment(BuildContext context, String invoice, String name, num paid, num left) {
  final s = AppState.read(context), key = s.moneyKey('bayar|$invoice|$paid');
  return sheet<Object>(
    context,
    (_) => FormSheet(
      'Terima pembayaran',
      [
        Field.count('amount', 'Nominal', value: left, required: true, help: 'Boleh sebagian, sisa ${rp(left)}'),
        const Field.pick('method', 'Cara bayar', methods, value: 'cash'),
        Field.text('reference', 'Nomor referensi', required: true, show: (v) => v['method'] != 'cash'),
      ],
      (v) => s.ask('POST', '/invoices/$invoice/payments', {
        'amount': v['amount'],
        'method': v['method'],
        'reference': ?v['reference'],
        'key': key,
      }),
      yes: 'Catat pembayaran',
      top: [Muted(name)],
    ),
  );
}

class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});
  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  String _st = 'open', _branch = 'Semua cabang';
  @override
  Widget build(BuildContext context) =>
      Loaded(key: ValueKey(_st), (s) => s.ask('GET', '/invoices?status=$_st'), (context, d, reload) {
        final l = (d as List).where((x) => _branch == 'Semua cabang' || x['branch'] == _branch).toList();
        final late = l.where((x) => x['late'] == true).toList(), s = AppState.of(context);
        num sum(List x) => x.fold(0, (a, i) => a + i['amount'] - i['paid']);
        return PageList(
          onRefresh: reload,
          children: [
            Choice(
              const {'open': 'Belum lunas', 'paid': 'Lunas', 'void': 'Dibatalkan', 'refunded': 'Dikembalikan'},
              _st,
              (v) => setState(() => _st = v),
            ),
            if (s.branches.length > 1)
              Pick(
                'Cabang',
                {
                  for (final b in ['Semua cabang', ...s.branches.map((b) => '${b['name']}')]) b: b,
                },
                _branch,
                (v) => setState(() => _branch = v),
              ),
            if (_st == 'open')
              HeroCard(
                children: [
                  const Text('Belum dibayar'),
                  Text(rp(sum(l)), style: context.text.displaySmall?.copyWith(color: Colors.white)),
                  Text('${late.length} tagihan lewat jatuh tempo, ${rp(sum(late))}'),
                ],
              ),
            Panel(
              children: [
                Lines([
                  for (final x in l)
                    PersonLine(
                      '${x['name']}',
                      '${x['package']} · ${rp(_st == 'open' ? x['amount'] - x['paid'] : x['amount'])}\n${x['number']}',
                      pills: [
                        if (_st == 'open')
                          Pill(
                            x['late'] == true
                                ? 'Lewat ${-daysBetween(now(), DateTime.parse(x['due_on']))} hari'
                                : 'Jatuh tempo ${tglIso(x['due_on'])}',
                            x['late'] == true ? Mood.bad : Mood.plain,
                          ),
                      ],
                      onTap: () => openMember(context, x['member_id'], reload),
                    ),
                ], empty: _st == 'open' ? 'Semua tagihan sudah lunas.' : 'Belum ada tagihan.'),
              ],
            ),
            if (d.length == 200) const Muted('Menampilkan 200 tagihan pertama.'),
          ],
        );
      });
}

const kinds = {'membership': 'Membership', 'pt': 'Paket PT', 'program': 'Program', 'upgrade': 'Upgrade'};
const _goals = {
  null: 'Tidak disarankan otomatis',
  'pemula': 'Pemula',
  'kurus': 'Menurunkan berat',
  'otot': 'Menambah otot',
  'kuat': 'Menambah kekuatan',
  'sehat': 'Lebih bugar',
};

class PackagesScreen extends StatelessWidget {
  const PackagesScreen({super.key});

  Future<void> _edit(BuildContext context, Map? p, Future<void> Function() reload) async {
    final s = AppState.read(context);
    bool notMember(Map v) => v['kind'] != 'membership';
    final r = await sheet<Object>(
      context,
      (_) => p == null
          ? FormSheet('Paket baru', [
              const Field.pick('kind', 'Jenis', {
                'membership': 'Membership',
                'pt': 'Paket PT',
                'program': 'Program',
              }, value: 'membership'),
              const Field.text('name', 'Nama', required: true, caps: TextCapitalization.words),
              const Field.count('price', 'Harga', required: true),
              Field.count('months', 'Lama (bulan)', required: true, show: (v) => !notMember(v)),
              Field.count('validDays', 'Masa berlaku (hari)', required: true, show: notMember),
              const Field.count('ptSessions', 'Sesi PT', value: 0),
              const Field.count('classSessions', 'Kelas', value: 0),
              const Field.count('freeSessions', 'Sesi gratis', value: 0),
              Field.pick('goal', 'Disarankan untuk', _goals, show: (v) => v['kind'] == 'program'),
              Field.text('description', 'Penjelasan singkat', show: (v) => v['kind'] == 'program'),
            ], (v) => s.ask('POST', '/packages', {...v}..removeWhere((_, x) => x == null)))
          : FormSheet(
              '${p['name']}',
              [
                Field.count('price', 'Harga', value: p['price'], required: true),
                Field.check('active', 'Dijual', value: p['active'] != false),
                if (p['kind'] == 'program') ...[
                  Field.pick('goal', 'Disarankan untuk', _goals, value: p['goal']),
                  Field.text('description', 'Penjelasan singkat', value: p['description']),
                ],
              ],
              (v) => s.ask('PATCH', '/packages/${p['id']}', v),
              top: const [Muted('Tagihan yang sudah dibuat tetap memakai harga lama.')],
            ),
    );
    if (r == null || !context.mounted) return;
    toast(context, 'Paket disimpan');
    await reload();
  }

  @override
  Widget build(BuildContext context) => Loaded(
    (s) => s.ask('GET', '/packages'),
    (context, d, reload) => PageList(
      onRefresh: reload,
      children: [
        FilledButton.icon(
          onPressed: () => _edit(context, null, reload),
          icon: const Icon(Icons.add),
          label: const Text('Paket baru'),
        ),
        for (final k in ['membership', 'pt', 'program'])
          if ((d as List).any((p) => p['kind'] == k))
            Panel(
              title: kinds[k],
              children: [
                Lines([
                  for (final p in d.where((p) => p['kind'] == k))
                    Line(
                      '${p['name']}',
                      [
                        rp(p['price']),
                        p['months'] == null ? '${p['valid_days']} hari' : '${p['months']} bulan',
                        if (p['pt_sessions'] > 0) '${p['pt_sessions']} sesi PT',
                        if (p['class_sessions'] > 0) '${p['class_sessions']} kelas',
                        if (p['free_sessions'] > 0) '${p['free_sessions']} sesi gratis',
                      ].join(' · '),
                      trailing: p['active'] == false ? const Pill('Tidak dijual') : null,
                      onTap: () => _edit(context, p, reload),
                    ),
                ]),
              ],
            ),
      ],
    ),
  );
}
