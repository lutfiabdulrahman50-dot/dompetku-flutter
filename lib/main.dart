import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const hijau = Color(0xFF1F4D3A);
const cats = ['Makan dan minum','Ngopi','Ngangkring','Transportasi','Perawatan diri','Kebutuhan pondok','Hiburan','Cicilan','Lain-lain'];
const incs = ['Gaji','Kiriman orang tua','Usaha','Hadiah','Lain-lain'];
SupabaseClient get db => Supabase.instance.client;
String rp(num n) => '${n < 0 ? '-' : ''}Rp${n.abs().toInt().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: 'https://hepqtptadmxqdnzzutca.supabase.co', anonKey: 'sb_publishable_1T9ubdhnMwzvftHFyrBN9A_FnaIbPWc');
  runApp(MaterialApp(
    title: 'DompetKu',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: hijau),
    darkTheme: ThemeData(colorSchemeSeed: hijau, brightness: Brightness.dark),
    home: StreamBuilder(
      stream: db.auth.onAuthStateChange,
      builder: (_, __) => db.auth.currentSession == null ? const Login() : const Beranda(),
    ),
  ));
}

void pesan(BuildContext c, String t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));
Future<bool> yakin(BuildContext c, String t) async => await showDialog<bool>(context: c, builder: (d) => AlertDialog(
  title: const Text('Konfirmasi'), content: Text(t), actions: [
    TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
    FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Lanjutkan')),
  ])) ?? false;

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final email = TextEditingController(), sandi = TextEditingController();
  Future<void> masuk() async {
    try {
      await db.auth.signInWithPassword(email: email.text.trim(), password: sandi.text);
    } catch (e) {
      if (mounted) pesan(context, 'Gagal masuk: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
    const Text('DompetKu', style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
    const Text('by Lutfi Abdulrahman'),
    TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
    TextField(controller: sandi, obscureText: true, decoration: const InputDecoration(labelText: 'Kata sandi')),
    const SizedBox(height: 20),
    FilledButton(onPressed: masuk, child: const Text('Masuk')),
  ])));
}

class Beranda extends StatefulWidget {
  const Beranda({super.key});
  @override
  State<Beranda> createState() => _BerandaState();
}

class _BerandaState extends State<Beranda> {
  List<Map<String, dynamic>> w = [], t = [];
  @override
  void initState() {
    super.initState();
    muat();
  }

  Future<void> muat() async {
    try {
      final a = await db.from('wallet_balances').select().order('name');
      final b = await db.from('transactions').select().order('date', ascending: false).order('created_at', ascending: false).limit(30);
      if (mounted) setState(() { w = a; t = b; });
    } catch (e) {
      if (mounted) pesan(context, 'Gagal memuat: $e');
    }
  }

  String nama(dynamic id) => w.where((x) => x['id'] == id).map((x) => x['name'] as String).firstOrNull ?? '';

  Future<void> jalankan(Future<dynamic> Function() aksi) async {
    try {
      await aksi();
    } catch (e) {
      if (mounted) pesan(context, 'Gagal: $e');
    }
    await muat();
  }

  Future<void> tambahKantong() async {
    final n = TextEditingController(), s = TextEditingController(text: '0');
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('Kantong baru'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: n, decoration: const InputDecoration(labelText: 'Nama')),
        TextField(controller: s, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Saldo awal')),
      ]),
      actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Simpan'))]));
    if (ok != true) return;
    final saldo = int.tryParse(s.text);
    if (n.text.trim().isEmpty || saldo == null) {
      if (mounted) pesan(context, 'Isi nama dan saldo (angka saja).');
      return;
    }
    await jalankan(() => db.from('wallets').insert({'name': n.text.trim(), 'initial_balance': saldo}));
  }

  Future<void> catat() async {
    if (w.isEmpty) return pesan(context, 'Buat kantong dulu.');
    final jenis = await showModalBottomSheet<String>(context: context, builder: (d) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      for (final j in const [['expense', '💸 Pengeluaran'], ['income', '💰 Pemasukan'], ['transfer', '🔁 Pindah kantong']])
        ListTile(title: Text(j[1]), onTap: () => Navigator.pop(d, j[0])),
    ])));
    if (jenis == null || !mounted) return;
    if (jenis == 'transfer' && w.length < 2) return pesan(context, 'Buat minimal 2 kantong.');
    final nominal = TextEditingController(), catatan = TextEditingController();
    String dari = w.first['id'], ke = w.last['id'];
    String kategori = jenis == 'income' ? incs.first : cats.first;
    Widget pilih(String label, String awal, List<DropdownMenuItem<String>> isi, void Function(String) ubah) =>
        DropdownButtonFormField<String>(initialValue: awal, isExpanded: true, decoration: InputDecoration(labelText: label), items: isi, onChanged: (v) => ubah(v!));
    final kantong = [for (final x in w) DropdownMenuItem<String>(value: x['id'], child: Text('${x['name']} (${rp(x['balance'])})'))];
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('Catat transaksi'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: nominal, autofocus: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nominal (Rp)')),
        pilih(jenis == 'income' ? 'Kantong tujuan' : 'Kantong sumber', dari, kantong, (v) => dari = v),
        if (jenis == 'transfer') pilih('Kantong tujuan', ke, kantong, (v) => ke = v)
        else pilih('Kategori', kategori, [for (final k in jenis == 'income' ? incs : cats) DropdownMenuItem(value: k, child: Text(k))], (v) => kategori = v),
        TextField(controller: catatan, decoration: const InputDecoration(labelText: 'Catatan')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Simpan')),
      ]));
    if (ok != true || !mounted) return;
    final n = int.tryParse(nominal.text) ?? 0;
    if (n <= 0) return pesan(context, 'Nominal harus angka lebih dari 0.');
    if (jenis == 'transfer' && dari == ke) return pesan(context, 'Kantong harus berbeda.');
    final saldo = w.firstWhere((x) => x['id'] == dari)['balance'] as num;
    if (jenis != 'income' && saldo < n && !await yakin(context, 'Saldo akan menjadi negatif. Lanjutkan?')) return;
    await jalankan(() => db.from('transactions').insert({
      'type': jenis, 'amount': n, 'wallet_id': dari, 'note': catatan.text,
      'to_wallet_id': jenis == 'transfer' ? ke : null,
      'category': jenis == 'transfer' ? null : kategori,
      'date': DateTime.now().toUtc().add(const Duration(hours: 7)).toIso8601String().substring(0, 10),
    }));
  }

  @override
  Widget build(BuildContext context) {
    final total = w.fold<num>(0, (s, x) => s + (x['balance'] as num));
    return Scaffold(
      appBar: AppBar(title: const Text('DompetKu\nby Lutfi Abdulrahman', style: TextStyle(fontSize: 16)), actions: [
        IconButton(tooltip: 'Keluar', onPressed: () => db.auth.signOut(), icon: const Icon(Icons.logout)),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: catat, label: const Text('+ Transaksi')),
      body: RefreshIndicator(onRefresh: muat, child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
        Card(color: hijau, child: ListTile(textColor: Colors.white, title: const Text('Saldo Anda'), subtitle: Text(rp(total), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold)))),
        for (final x in w) Card(child: ListTile(title: Text(x['name']), trailing: Text(rp(x['balance'])))),
        TextButton(onPressed: tambahKantong, child: const Text('Tambah kantong')),
        const Text('Transaksi terbaru (tekan lama untuk hapus)'),
        for (final x in t) ListTile(
          title: Text(x['category'] ?? 'Pindah kantong'),
          subtitle: Text('${x['date']}, ${nama(x['wallet_id'])}${x['to_wallet_id'] == null ? '' : ' ke ${nama(x['to_wallet_id'])}'}'),
          trailing: Text('${x['type'] == 'income' ? '+' : x['type'] == 'expense' ? '-' : ''}${rp(x['amount'])}'),
          onLongPress: () async {
            if (await yakin(context, 'Hapus transaksi ini? Saldo akan dihitung ulang.')) {
              await jalankan(() => db.from('transactions').delete().eq('id', x['id']));
            }
          },
        ),
      ])),
    );
  }
}
