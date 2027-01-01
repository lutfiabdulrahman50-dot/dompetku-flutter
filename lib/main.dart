import 'dart:math';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const hijau = Color(0xFF1F4D3A);
const cats = ['Makan dan minum','Ngopi','Ngangkring','Transportasi','Perawatan diri','Kebutuhan pondok','Hiburan','Cicilan','Lain-lain'];
const incs = ['Gaji','Kiriman orang tua','Usaha','Hadiah','Lain-lain'];
final notif = FlutterLocalNotificationsPlugin();
final tema = ValueNotifier(ThemeMode.system);
SupabaseClient get db => Supabase.instance.client;
String rp(num n) => '${n < 0 ? '-' : ''}Rp${n.abs().toInt().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: 'https://hepqtptadmxqdnzzutca.supabase.co', anonKey: 'sb_publishable_1T9ubdhnMwzvftHFyrBN9A_FnaIbPWc', authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.implicit));
  await notif.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  final t = db.auth.currentUser?.userMetadata?['tema'];
  if (t != null) tema.value = t == 'gelap' ? ThemeMode.dark : ThemeMode.light;
  runApp(ValueListenableBuilder<ThemeMode>(valueListenable: tema, builder: (_, mode, __) => MaterialApp(
    themeMode: mode,
    title: 'DompetKu',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: hijau),
    darkTheme: ThemeData(colorSchemeSeed: hijau, brightness: Brightness.dark),
    home: StreamBuilder(
      stream: db.auth.onAuthStateChange,
      builder: (_, __) => db.auth.currentSession == null ? const Login() : const Beranda(),
    ),
  )));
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

  static const web = 'https://dompetku-swart.vercel.app';
  Future<void> daftar() async {
    if (!email.text.contains('@') || sandi.text.length < 8) return pesan(context, 'Isi email dan kata sandi minimal 8 karakter, lalu tekan Daftar.');
    try {
      await db.auth.signUp(email: email.text.trim(), password: sandi.text, emailRedirectTo: web);
      if (mounted) pesan(context, 'Cek email Anda untuk konfirmasi, lalu masuk di sini.');
    } catch (e) {
      if (mounted) pesan(context, 'Gagal daftar: $e');
    }
  }

  Future<void> lupa() async {
    if (!email.text.contains('@')) return pesan(context, 'Isi email dulu, lalu tekan Lupa kata sandi.');
    try {
      await db.auth.resetPasswordForEmail(email.text.trim(), redirectTo: web);
      if (mounted) pesan(context, 'Cek email. Tautannya membuka versi web untuk membuat sandi baru.');
    } catch (e) {
      if (mounted) pesan(context, 'Gagal mengirim: $e');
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
    OutlinedButton(onPressed: daftar, child: const Text('Daftar akun baru')),
    TextButton(onPressed: lupa, child: const Text('Lupa kata sandi?')),
  ])));
}

class Beranda extends StatefulWidget {
  const Beranda({super.key});
  @override
  State<Beranda> createState() => _BerandaState();
}

class _BerandaState extends State<Beranda> {
  List<Map<String, dynamic>> w = [], t = [], anggaran = [];
  int hal = 0;
  String get bulan => DateTime.now().toUtc().add(const Duration(hours: 7)).toIso8601String().substring(0, 7);
  Map<String, num> get batas {
    final m = <String, num>{};
    for (final b in anggaran) {
      if ((b['month'] as String).compareTo('$bulan-01') <= 0) m.putIfAbsent(b['category'], () => b['amount'] as num);
    }
    return m;
  }

  num terpakai([String k = '']) => t.where((x) => x['type'] == 'expense' && (x['date'] as String).startsWith(bulan) && (k == '' || x['category'] == k)).fold<num>(0, (s, x) => s + (x['amount'] as num));
  List<String> get lewat => [for (final k in ['', ...cats]) if ((batas[k] ?? 0) > 0 && terpakai(k) > batas[k]!) '${k == '' ? 'Total anggaran' : k} lewat ${rp(terpakai(k) - batas[k]!)}'];
  @override
  void initState() {
    super.initState();
    muat();
    notif.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  }

  Future<void> muat() async {
    try {
      final a = await db.from('wallet_balances').select().order('name');
      final b = <Map<String, dynamic>>[];
      while (true) {
        final p = await db.from('transactions').select().order('date', ascending: false).order('created_at', ascending: false).order('id').range(b.length, b.length + 999);
        b.addAll(p);
        if (p.length < 1000) break;
      }
      final g = await db.from('budgets').select().order('month', ascending: false);
      if (mounted) setState(() { w = a; t = b; anggaran = g; });
    } catch (e) {
      if (mounted) pesan(context, 'Gagal memuat: $e');
    }
  }

  String nama(dynamic id) => w.where((x) => x['id'] == id).map((x) => x['name'] as String).firstOrNull ?? '';

  Future<bool> jalankan(Future<dynamic> Function() aksi) async {
    try {
      await aksi();
    } catch (e) {
      if (mounted) pesan(context, 'Gagal: $e');
      return false;
    }
    await muat();
    return true;
  }

  Future<void> tambahKantong([Map<String, dynamic>? lama]) async {
    final n = TextEditingController(text: lama?['name']), s = TextEditingController(text: '${lama?['initial_balance'] ?? 0}');
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: Text(lama == null ? 'Kantong baru' : 'Ubah kantong'),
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
    final data = {'name': n.text.trim(), 'initial_balance': saldo};
    await jalankan(() => lama == null ? db.from('wallets').insert(data) : db.from('wallets').update(data).eq('id', lama['id']));
  }

  num efek(Map? x, dynamic id) {
    if (x == null) return 0;
    final n = x['amount'] as num;
    if (x['type'] == 'income') return x['wallet_id'] == id ? n : 0;
    return x['wallet_id'] == id ? -n : (x['to_wallet_id'] == id ? n : 0);
  }

  Future<bool> aman(Map? lama, Map? baru) async {
    final minus = w.where((x) { final d = efek(baru, x['id']) - efek(lama, x['id']); return d < 0 && (x['balance'] as num) + d < 0; });
    return minus.isEmpty || await yakin(context, 'Saldo ${minus.map((x) => x['name']).join(', ')} akan menjadi negatif. Lanjutkan?');
  }

  Future<void> catat([Map<String, dynamic>? lama]) async {
    if (w.isEmpty) return pesan(context, 'Buat kantong dulu.');
    final String? jenis = lama?['type'] ?? await showModalBottomSheet<String>(context: context, builder: (d) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      for (final j in const [['expense', '💸 Pengeluaran'], ['income', '💰 Pemasukan'], ['transfer', '🔁 Pindah kantong']])
        ListTile(title: Text(j[1]), onTap: () => Navigator.pop(d, j[0])),
    ])));
    if (jenis == null || !mounted) return;
    if (jenis == 'transfer' && w.length < 2) return pesan(context, 'Buat minimal 2 kantong.');
    final nominal = TextEditingController(text: lama == null ? '' : '${lama['amount']}'), catatan = TextEditingController(text: lama?['note']);
    String dari = lama?['wallet_id'] ?? w.first['id'], ke = lama?['to_wallet_id'] ?? w.last['id'];
    String kategori = lama?['category'] ?? (jenis == 'income' ? incs.first : cats.first);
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
    final data = {
      'type': jenis, 'amount': n, 'wallet_id': dari, 'note': catatan.text,
      'to_wallet_id': jenis == 'transfer' ? ke : null,
      'category': jenis == 'transfer' ? null : kategori,
      'date': lama?['date'] ?? DateTime.now().toUtc().add(const Duration(hours: 7)).toIso8601String().substring(0, 10),
    };
    if (!await aman(lama, data)) return;
    final ok2 = await jalankan(() => lama == null ? db.from('transactions').insert(data) : db.from('transactions').update(data).eq('id', lama['id']));
    if (ok2 && jenis == 'expense' && mounted && lewat.isNotEmpty) {
      notif.show(1, 'Woy Miskin, Duitmu Limit!', lewat.join(', '), const NotificationDetails(android: AndroidNotificationDetails('budget', 'Anggaran', importance: Importance.max, priority: Priority.high)));
      await showDialog(context: context, builder: (d) => AlertDialog(
        title: const Text('Woy Miskin, Duitmu Limit!'), content: Text(lewat.join('\n')),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Oke'))]));
    }
  }

  Future<void> aturBatas(String k) async {
    final c = TextEditingController(text: '${(batas[k] ?? 0).toInt()}');
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: Text(k == '' ? 'Total anggaran' : k),
      content: TextField(controller: c, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Batas (Rp), 0 untuk menghapus')),
      actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Simpan'))]));
    final n = int.tryParse(c.text);
    if (ok != true || n == null || n < 0) return;
    await jalankan(() => db.from('budgets').upsert({'user_id': db.auth.currentUser!.id, 'month': '$bulan-01', 'category': k, 'amount': n}));
  }

  Future<String?> isian(String judul, {bool rahasia = false}) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: Text(judul), content: TextField(controller: c, obscureText: rahasia, keyboardType: rahasia ? null : TextInputType.number),
      actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Simpan'))]));
    return ok == true ? c.text : null;
  }

  String get gajian {
    final g = db.auth.currentUser?.userMetadata?['payday'] as int?;
    if (g == null) return 'Atur tanggal gajian di menu';
    final s = DateTime.now().toUtc().add(const Duration(hours: 7)), hari = DateTime.utc(s.year, s.month, s.day);
    DateTime pada(int m) => DateTime.utc(s.year, m, min(g, DateTime.utc(s.year, m + 1, 0).day));
    var d = pada(s.month);
    if (d.isBefore(hari)) d = pada(s.month + 1);
    final sisa = d.difference(hari).inDays;
    return sisa == 0 ? 'Hari ini gajian' : 'Gajian $sisa hari lagi';
  }

  Future<void> buatPdf() async {
    final d = t.where((x) => (x['date'] as String).startsWith(bulan)).toList();
    num jumlah(String j) => d.where((x) => x['type'] == j).fold<num>(0, (s, x) => s + (x['amount'] as num));
    const hj = PdfColor.fromInt(0xFF1F4D3A);
    pw.Widget tabel(String judul, List<String> kepala, List<List<String>> isi) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.SizedBox(height: 16), pw.Text(judul, style: pw.TextStyle(fontSize: 13, color: hj, fontWeight: pw.FontWeight.bold)), pw.SizedBox(height: 4),
      pw.TableHelper.fromTextArray(headers: kepala, data: isi, headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold), headerDecoration: const pw.BoxDecoration(color: hj), cellStyle: const pw.TextStyle(fontSize: 9)),
    ]);
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(maxPages: 200, build: (_) => [
      pw.Text('Laporan Keuangan DompetKu', style: pw.TextStyle(fontSize: 20, color: hj, fontWeight: pw.FontWeight.bold)),
      pw.Text('by Lutfi Abdulrahman | Periode $bulan'),
      tabel('Ringkasan', ['Keterangan', 'Jumlah'], [['Pemasukan', rp(jumlah('income'))], ['Pengeluaran', rp(jumlah('expense'))], ['Selisih', rp(jumlah('income') - jumlah('expense'))]]),
      tabel('Per kategori', ['Kategori', 'Jumlah'], [for (final k in cats) if (terpakai(k) > 0) [k, rp(terpakai(k))]]),
      tabel('Saldo kantong saat ini', ['Kantong', 'Saldo'], [for (final x in w) [x['name'], rp(x['balance'])]]),
      pw.SizedBox(height: 16),
      pw.Text('Rincian transaksi', style: pw.TextStyle(fontSize: 13, color: hj)),
      pw.TableHelper.fromTextArray(headers: ['Tanggal', 'Kategori', 'Kantong', 'Catatan', 'Nominal'], cellStyle: const pw.TextStyle(fontSize: 9), data: [
        for (final x in d.reversed) [x['date'], x['category'] ?? 'Pindah', '${nama(x['wallet_id'])}${x['to_wallet_id'] == null ? '' : ' ke ${nama(x['to_wallet_id'])}'}', x['note'] ?? '', rp(x['amount'])]
      ]),
    ]));
    await Printing.sharePdf(bytes: await doc.save(), filename: 'DompetKu-$bulan.pdf');
  }

  Widget bar(String k) {
    final lim = batas[k] ?? 0, pakai = terpakai(k), penuh = lim > 0 && pakai >= lim;
    final isi = lim > 0 ? (pakai / lim).clamp(0.0, 1.0).toDouble() : (terpakai() > 0 ? pakai / terpakai() : 0.0);
    return InkWell(onTap: hal == 1 ? () => aturBatas(k) : null, child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(k == '' ? 'Total' : k, style: TextStyle(color: penuh ? Colors.red : null)),
        Text(lim > 0 ? 'Sisa ${rp(pakai >= lim ? 0 : lim - pakai)}' : rp(pakai), style: TextStyle(fontWeight: FontWeight.bold, color: penuh ? Colors.red : null)),
      ]),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (_, c) => ClipRRect(borderRadius: BorderRadius.circular(4), child: Container(
        width: c.maxWidth, height: 8, color: Colors.grey.withAlpha(60), alignment: Alignment.centerLeft,
        child: penuh ? const BarMerah() : ClipRect(child: Align(alignment: Alignment.centerLeft, widthFactor: isi.toDouble(), child: Container(width: c.maxWidth, height: 8, decoration: BoxDecoration(
          color: penuh ? Colors.red : null,
          gradient: penuh ? null : const LinearGradient(colors: [Color(0xFF2F7D5B), Color(0xFF2F7D5B), Colors.amber, Colors.red], stops: [0, .55, .75, 1]))))),
      ))),
    ])));
  }

  final kotakCari = TextEditingController();
  String cari = '', fJenis = '', fPeriode = '', fKategori = '', fKantong = '';
  DateTimeRange? rentang;
  String tgl(DateTime d) => d.toIso8601String().substring(0, 10);

  List<Map<String, dynamic>> get tersaring {
    final kini = DateTime.now().toUtc().add(const Duration(hours: 7));
    var awal = '', akhir = '9999';
    final hari = int.tryParse(fPeriode);
    if (hari != null) { awal = tgl(kini.subtract(Duration(days: hari - 1))); akhir = tgl(kini); }
    if (fPeriode == 'pilih' && rentang != null) { awal = tgl(rentang!.start); akhir = tgl(rentang!.end); }
    return t.where((x) {
      final d = x['date'] as String;
      return (fJenis == '' || x['type'] == fJenis) && (fKategori == '' || x['category'] == fKategori) &&
          (fKantong == '' || x['wallet_id'] == fKantong || x['to_wallet_id'] == fKantong) &&
          d.compareTo(awal) >= 0 && d.compareTo(akhir) <= 0 &&
          '${x['category'] ?? 'Pindah kantong'} ${x['note'] ?? ''} ${x['source'] ?? ''} ${x['amount']}'.toLowerCase().contains(cari.toLowerCase());
    }).toList();
  }

  Future<void> saring() async {
    var j = fJenis, p = fPeriode, k = fKategori, d = fKantong;
    var r = rentang;
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (c) => StatefulBuilder(builder: (c, perbarui) {
      Widget grup(String judul, Map<String, String> isi, String pilihan, void Function(String) ubah) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(judul, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
        Wrap(spacing: 8, runSpacing: 4, children: [for (final e in isi.entries) ChoiceChip(label: Text(e.value), selected: pilihan == e.key, onSelected: (_) => perbarui(() => ubah(e.key)))]),
      ]);
      return SafeArea(child: SizedBox(height: MediaQuery.of(c).size.height * .75, child: Column(children: [
        const Padding(padding: EdgeInsets.all(14), child: Text('Filter transaksi', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          grup('Jenis', const {'': 'Semua', 'income': 'Pemasukan', 'expense': 'Pengeluaran', 'transfer': 'Pindah kantong'}, j, (v) => j = v),
          grup('Tanggal', const {'': 'Semua', '7': '7 hari terakhir', '30': '30 hari terakhir', '90': '90 hari terakhir'}, p, (v) => p = v),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(icon: const Icon(Icons.calendar_month),
            label: Text(p == 'pilih' && r != null ? '${tgl(r!.start)} s.d. ${tgl(r!.end)}' : 'Pilih tanggal'),
            onPressed: () async {
              final hasil = await showDateRangePicker(context: c, firstDate: DateTime(2020), lastDate: DateTime(2100), initialDateRange: r);
              if (hasil != null) perbarui(() { r = hasil; p = 'pilih'; });
            })),
          grup('Kategori', {'': 'Semua', for (final x in {...cats, ...incs}) x: x}, k, (v) => k = v),
          grup('Kantong', {'': 'Semua', for (final x in w) x['id'] as String: x['name'] as String}, d, (v) => d = v),
        ])),
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => perbarui(() { j = p = k = d = ''; r = null; }), child: const Text('Hapus'))),
          const SizedBox(width: 12),
          Expanded(child: FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Terapkan'))),
        ])),
      ])));
    }));
    if (ok == true) setState(() { fJenis = j; fPeriode = p; fKategori = k; fKantong = d; rentang = r; });
  }

  Widget item(Map<String, dynamic> x) => ListTile(
          title: Text(x['category'] ?? 'Pindah kantong'),
          subtitle: Text('${x['date']}, ${nama(x['wallet_id'])}${x['to_wallet_id'] == null ? '' : ' ke ${nama(x['to_wallet_id'])}'}'),
          trailing: Text('${x['type'] == 'income' ? '+' : x['type'] == 'expense' ? '-' : ''}${rp(x['amount'])}'),
          onTap: () => catat(x),
          onLongPress: () async {
            if (await yakin(context, 'Hapus transaksi ini? Saldo akan dihitung ulang.') && await aman(x, null)) {
              await jalankan(() => db.from('transactions').delete().eq('id', x['id']));
            }
          },
        );

  @override
  Widget build(BuildContext context) {
    final total = w.fold<num>(0, (s, x) => s + (x['balance'] as num));
    return Latar(child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('DompetKu\nby Lutfi Abdulrahman', style: TextStyle(fontSize: 16)), actions: [
        IconButton(tooltip: 'Keluar', onPressed: () => db.auth.signOut(), icon: const Icon(Icons.logout)),
      ]),
      drawer: Drawer(child: SafeArea(child: Builder(builder: (d) => ListView(children: [
        for (final (i, n) in const ['Beranda', 'Anggaran', 'Riwayat transaksi'].indexed)
          ListTile(title: Text(n), selected: hal == i, onTap: () { setState(() => hal = i); Navigator.pop(d); }),
        ListTile(title: const Text('🌓 Mode gelap / terang'), onTap: () {
          final gelap = Theme.of(context).brightness != Brightness.dark;
          tema.value = gelap ? ThemeMode.dark : ThemeMode.light;
          db.auth.updateUser(UserAttributes(data: {'tema': gelap ? 'gelap' : 'terang'})).ignore();
        }),
        ListTile(title: const Text('📄 Ekspor PDF bulan ini'), onTap: () { Navigator.pop(d); buatPdf(); }),
        ListTile(title: const Text('📅 Tanggal gajian'), onTap: () async {
          Navigator.pop(d);
          final g = int.tryParse(await isian('Tanggal gajian (1-31)') ?? '');
          if (g != null && g >= 1 && g <= 31) await jalankan(() => db.auth.updateUser(UserAttributes(data: {'payday': g})));
        }),
        ListTile(title: const Text('🔑 Ubah kata sandi'), onTap: () async {
          Navigator.pop(d);
          final p = await isian('Kata sandi baru (min. 8)', rahasia: true);
          if (p != null && p.length >= 8) await jalankan(() => db.auth.updateUser(UserAttributes(password: p)));
        }),
      ])))),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => catat(), label: const Text('+ Transaksi')),
      body: RefreshIndicator(onRefresh: muat, child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: hal == 2 ? [
        TextField(onChanged: (v) => setState(() => cari = v), controller: kotakCari,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Cari transaksi', border: const OutlineInputBorder(),
            suffixIcon: IconButton(icon: const Icon(Icons.tune), tooltip: 'Filter', onPressed: saring))),
        Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('${tersaring.length} transaksi${[fJenis, fPeriode, fKategori, fKantong].any((x) => x != '') ? ' (difilter)' : ''}')),
        for (final x in tersaring) item(x),
      ] : hal == 1 ? [
        const Text('Anggaran bulan ini (ketuk untuk mengubah)'),
        for (final k in ['', ...cats]) bar(k),
      ] : [
        Kaca(warna: hijau, child: ListTile(textColor: Colors.white, title: const Text('Saldo Anda'), subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rp(total), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white)),
          Text(gajian, style: const TextStyle(fontSize: 14, color: Colors.white70)),
        ]))),
        for (final p in lewat) Kaca(child: ListTile(title: Text('⚠️ $p', style: const TextStyle(color: Colors.red)))),
        for (final x in w) Kaca(child: ListTile(title: Text(x['name']), trailing: Text(rp(x['balance']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          onTap: () => tambahKantong(x),
          onLongPress: () async {
            if (await yakin(context, 'Hapus kantong ${x['name']}?')) await jalankan(() => db.from('wallets').delete().eq('id', x['id']));
          })),
        TextButton(onPressed: () => tambahKantong(), child: const Text('Tambah kantong')),
        const Padding(padding: EdgeInsets.only(top: 12), child: Text('Pengeluaran per kategori')),
        for (final k in cats) if (terpakai(k) > 0 || (batas[k] ?? 0) > 0) bar(k),
        const SizedBox(height: 12),
        const Text('Transaksi terbaru (ketuk untuk ubah, tahan untuk hapus)'),
        for (final x in t.take(30)) item(x),
        TextButton(onPressed: () => setState(() => hal = 2), child: const Text('Lihat semua riwayat')),
      ])),
    ));
  }
}

class Gerak extends StatefulWidget {
  const Gerak({super.key, required this.detik, required this.isi});
  final int detik;
  final Widget Function(double) isi;
  @override
  State<Gerak> createState() => _GerakState();
}

class _GerakState extends State<Gerak> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.detik * 1000 + Random().nextInt(900)))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: c, builder: (_, __) => widget.isi(c.value));
}

class Latar extends StatelessWidget {
  const Latar({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ColoredBox(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0D1411) : Theme.of(context).colorScheme.surface, child: Stack(children: [
    Positioned.fill(child: Gerak(detik: 24, isi: (v) => Stack(children: [
      for (final (i, warna) in const [Color(0xFF5EEAD4), Color(0xFF7DD3FC), Color(0xFFBEF264)].indexed)
        Align(alignment: Alignment(sin(v * 2 * pi + i * 2.1), cos(v * 4 * pi + i * 1.3)), child: Container(width: 320, height: 320,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [warna.withAlpha(Theme.of(context).brightness == Brightness.dark ? 22 : 110), warna.withAlpha(0)])))),
    ]))),
    child,
  ]));
}

class Kaca extends StatelessWidget {
  const Kaca({super.key, required this.child, this.warna});
  final Widget child;
  final Color? warna;
  @override
  Widget build(BuildContext context) {
    final gelap = Theme.of(context).brightness == Brightness.dark;
    final dasar = warna?.withAlpha(220) ?? (gelap ? const Color(0xF21A2520) : Colors.white.withAlpha(110));
    return Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: ClipRRect(borderRadius: BorderRadius.circular(22), child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
      child: Container(
        decoration: BoxDecoration(color: dasar, borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white.withAlpha(gelap ? 28 : 230), width: 1.5)),
        child: Stack(children: [
          Material(type: MaterialType.transparency, child: child),
          Positioned.fill(child: IgnorePointer(child: Gerak(detik: 5, isi: (v) => Align(alignment: Alignment(-3 + 6 * v, 0), child: FractionallySizedBox(widthFactor: .3, heightFactor: 1,
            child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.white.withAlpha(0), Colors.white.withAlpha(gelap ? 10 : 80), Colors.white.withAlpha(0)])))))))),
        ]),
      ))));
  }
}

class BarMerah extends StatelessWidget {
  const BarMerah({super.key});
  @override
  Widget build(BuildContext context) => Gerak(detik: 1, isi: (v) => Container(height: 8, decoration: BoxDecoration(gradient: LinearGradient(
    begin: Alignment(-1 + 2 * v, 0), end: Alignment(1 + 2 * v, 0), tileMode: TileMode.repeated,
    colors: const [Color(0xFFB91C1C), Color(0xFFF97316), Colors.amber, Color(0xFFF97316), Color(0xFFB91C1C)]))));
}
