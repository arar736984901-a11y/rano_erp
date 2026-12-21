import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RanoErpApp());
}

class RanoErpApp extends StatelessWidget {
  const RanoErpApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'رانو المتكامل ERP',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0E4D64)),
        useMaterial3: true,
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: AuthGate(),
      ),
    );
  }
}

class AuthCrypto {
  static String hashPassword(String username, String password) {
    final raw = '${username.trim().toLowerCase()}::$password';
    return sha256.convert(utf8.encode(raw)).toString();
  }
}

class AppDb {
  AppDb._();
  static final AppDb instance = AppDb._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'rano_onyx_erp.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE company_profile (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            name TEXT NOT NULL,
            phone TEXT NOT NULL DEFAULT '',
            address TEXT NOT NULL DEFAULT '',
            tax_no TEXT NOT NULL DEFAULT '',
            logo_path TEXT NOT NULL DEFAULT '',
            print_mode TEXT NOT NULL DEFAULT 'A4'
          )
        ''');

        await db.execute('''
          CREATE TABLE branches (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            code TEXT NOT NULL,
            name TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE warehouses (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            code TEXT NOT NULL,
            name TEXT NOT NULL,
            branch_id INTEGER,
            FOREIGN KEY (branch_id) REFERENCES branches(id) ON DELETE SET NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE cost_centers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            code TEXT NOT NULL,
            name TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            username TEXT NOT NULL UNIQUE,
            full_name TEXT NOT NULL,
            password_hash TEXT NOT NULL,
            role TEXT NOT NULL DEFAULT 'admin',
            can_post INTEGER NOT NULL DEFAULT 1,
            can_close INTEGER NOT NULL DEFAULT 1,
            can_manage_users INTEGER NOT NULL DEFAULT 1,
            is_active INTEGER NOT NULL DEFAULT 1
          )
        ''');

        await db.execute('''
          CREATE TABLE accounts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            code TEXT NOT NULL UNIQUE,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            parent_id INTEGER,
            is_locked INTEGER NOT NULL DEFAULT 0,
            balance REAL NOT NULL DEFAULT 0,
            FOREIGN KEY (parent_id) REFERENCES accounts(id) ON DELETE RESTRICT
          )
        ''');

        await db.execute('''
          CREATE TABLE fiscal_periods (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            period_type TEXT NOT NULL,
            start_date TEXT NOT NULL,
            end_date TEXT NOT NULL,
            is_closed INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.insert('company_profile', {
          'id': 1,
          'name': 'منشأة رانو المتكاملة',
          'phone': '',
          'address': '',
          'tax_no': '',
          'logo_path': '',
          'print_mode': 'A4',
        });

        await db.insert('branches', {'code': 'BR-01', 'name': 'الفرع الرئيسي'});
        await db.insert('warehouses', {'code': 'WH-01', 'name': 'المخزن الرئيسي', 'branch_id': 1});
        await db.insert('cost_centers', {'code': 'CC-01', 'name': 'المركز العام'});

        await db.insert('users', {
          'username': 'admin',
          'full_name': 'المدير العام',
          'password_hash': AuthCrypto.hashPassword('admin', '1234'),
          'role': 'admin',
          'can_post': 1,
          'can_close': 1,
          'can_manage_users': 1,
          'is_active': 1,
        });

        final rootAssets = await db.insert('accounts', {'code': '1', 'name': 'الأصول', 'type': 'أصل', 'parent_id': null});
        final rootLiab = await db.insert('accounts', {'code': '2', 'name': 'الالتزامات', 'type': 'التزام', 'parent_id': null});
        final rootRev = await db.insert('accounts', {'code': '4', 'name': 'الإيرادات', 'type': 'إيراد', 'parent_id': null});
        final rootExp = await db.insert('accounts', {'code': '5', 'name': 'المصروفات', 'type': 'مصروف', 'parent_id': null});

        final cashParent = await db.insert('accounts', {'code': '11', 'name': 'النقدية والبنوك', 'type': 'أصل', 'parent_id': rootAssets});
        await db.insert('accounts', {'code': '1101', 'name': 'الصندوق الرئيسي', 'type': 'نقدي', 'parent_id': cashParent});
        await db.insert('accounts', {'code': '1102', 'name': 'البنك الرئيسي', 'type': 'بنك', 'parent_id': cashParent});
        await db.insert('accounts', {'code': '2101', 'name': 'الموردون', 'type': 'التزام', 'parent_id': rootLiab});
        await db.insert('accounts', {'code': '4101', 'name': 'المبيعات', 'type': 'إيراد', 'parent_id': rootRev});
        await db.insert('accounts', {'code': '5101', 'name': 'المشتريات', 'type': 'مصروف', 'parent_id': rootExp});

        final now = DateTime.now();
        await db.insert('fiscal_periods', {
          'title': 'السنة المالية ${now.year}',
          'period_type': 'سنوي',
          'start_date': '${now.year}-01-01',
          'end_date': '${now.year}-12-31',
          'is_closed': 0,
        });
      },
    );
    return _db!;
  }

  Future?> login(String username, String password) async {
    final db = await database;
    final hash = AuthCrypto.hashPassword(username, password);
    final rows = await db.query(
      'users',
      where: 'LOWER(username) = ? AND password_hash = ? AND is_active = 1',
      whereArgs: [username.trim().toLowerCase(), hash],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List>> getAccounts() async =>
      (await database).query('accounts', orderBy: 'code ASC');

  Future<void> addChildAccount({
    required String name,
    required String type,
    required int parentId,
    double openingBalance = 0,
  }) async {
    final db = await database;
    final parentRows = await db.query('accounts', where: 'id = ?', whereArgs: [parentId], limit: 1);
    final parentCode = parentRows.isNotEmpty ? parentRows.first['code'].toString() : '9';
    final siblings = await db.query('accounts', where: 'parent_id = ?', whereArgs: [parentId]);
    final nextSeq = siblings.length + 1;
    final newCode = '$parentCode${nextSeq.toString().padLeft(2, '0')}';

    await db.insert('accounts', {
      'code': newCode,
      'name': name.trim(),
      'type': type,
      'parent_id': parentId,
      'balance': openingBalance,
    });
  }

  Future<void> toggleLockAccount(int id, int locked) async {
    await (await database).update('accounts', {'is_locked': locked}, where: 'id = ?', whereArgs: [id]);
  }

  Future> getCompany() async {
    final rows = await (await database).query('company_profile', where: 'id = 1', limit: 1);
    return rows.first;
  }

  Future<void> saveCompany(Map<String, dynamic> data) async {
    await (await database).update('company_profile', data, where: 'id = 1');
  }

  Future<String> exportBackupFile() async {
    final dbDir = await getDatabasesPath();
    final srcPath = p.join(dbDir, 'rano_onyx_erp.db');
    final extDir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
    final backupName = 'rano_backup_${DateTime.now().millisecondsSinceEpoch}.db';
    final dstPath = p.join(extDir.path, backupName);
    await File(srcPath).copy(dstPath);
    return dstPath;
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _userCtrl = TextEditingController(text: 'admin');
  final _passCtrl = TextEditingController(text: '1234');
  String? _error;
  bool _busy = false;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final user = await AppDb.instance.login(_userCtrl.text, _passCtrl.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (user == null) {
      setState(() => _error = 'اسم المستخدم أو كلمة المرور غير صحيحة');
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: MainErpShell(currentUser: user),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.verified_user, size: 46),
                    const SizedBox(height: 8),
                    const Text('رانو المتكامل ERP', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    const Text('تسجيل الدخول (أوفلاين - SQLite)', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    TextField(controller: _userCtrl, decoration: const InputDecoration(labelText: 'اسم المستخدم', border: OutlineInputBorder())),
                    const SizedBox(height: 10),
                    TextField(controller: _passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور', border: OutlineInputBorder())),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(_busy ? 'جاري التحقق...' : 'دخول'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainErpShell extends StatefulWidget {
  final Map<String, dynamic> currentUser;
  const MainErpShell({super.key, required this.currentUser});

  @override
  State<MainErpShell> createState() => _MainErpShellState();
}

class _MainErpShellState extends State<MainErpShell> {
  List> _accounts = [];
  Map<String, dynamic>? _company;
  bool _loading = true;
  String _section = 'الدليل';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final accs = await AppDb.instance.getAccounts();
    final comp = await AppDb.instance.getCompany();
    if (!mounted) return;
    setState(() {
      _accounts = accs;
      _company = comp;
      _loading = false;
    });
  }

  Future<void> _addAccountDialog() async {
    if (_accounts.isEmpty) return;
    final nameCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0');
    int parentId = _accounts.first['id'] as int;
    String type = 'أصل';

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
            title: const Text('إضافة حساب مرتبط بالأب'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    value: parentId,
                    decoration: const InputDecoration(labelText: 'الحساب الأب'),
                    items: _accounts
                        .map((a) => DropdownMenuItem<int>(
                              value: a['id'] as int,
                              child: Text('${a['code']} - ${a['name']}'),
                            ))
                        .toList(),
                    onChanged: (v) => setS(() => parentId = v ?? parentId),
                  ),
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم الحساب')),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع الحساب'),
                    items: const ['أصل', 'التزام', 'نقدي', 'بنك', 'إيراد', 'مصروف']
                        .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                        .toList(),
                    onChanged: (v) => setS(() => type = v ?? type),
                  ),
                  TextField(
                    controller: balCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'الرصيد الافتتاحي'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('خروج')),
              FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty) return;
                  await AppDb.instance.addChildAccount(
                    name: nameCtrl.text,
                    type: type,
                    parentId: parentId,
                    openingBalance: double.tryParse(balCtrl.text.trim()) ?? 0,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadAll();
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editCompanyDialog() async {
    final comp = _company ?? {};
    final nameCtrl = TextEditingController(text: comp['name']?.toString() ?? '');
    final phoneCtrl = TextEditingController(text: comp['phone']?.toString() ?? '');
    final addrCtrl = TextEditingController(text: comp['address']?.toString() ?? '');
    final taxCtrl = TextEditingController(text: comp['tax_no']?.toString() ?? '');
    String logoPath = comp['logo_path']?.toString() ?? '';
    String printMode = comp['print_mode']?.toString() ?? 'A4';

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
            title: const Text('بيانات المنشأة والشعار'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (picked != null) {
                        setS(() => logoPath = picked.path);
                      }
                    },
                    icon: const Icon(Icons.image),
                    label: Text(logoPath.isEmpty ? 'اختيار شعار من المعرض' : 'تم اختيار الشعار'),
                  ),
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم المنشأة')),
                  TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'الهاتف')),
                  TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'العنوان')),
                  TextField(controller: taxCtrl, decoration: const InputDecoration(labelText: 'الرقم الضريبي')),
                  DropdownButtonFormField<String>(
                    value: printMode,
                    decoration: const InputDecoration(labelText: 'نوع الطباعة الافتراضي'),
                    items: const [
                      DropdownMenuItem(value: 'A4', child: Text('طباعة عادية A4')),
                      DropdownMenuItem(value: 'THERMAL_80', child: Text('حراري 80mm')),
                      DropdownMenuItem(value: 'THERMAL_58', child: Text('حراري 58mm')),
                    ],
                    onChanged: (v) => setS(() => printMode = v ?? 'A4'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('خروج')),
              FilledButton(
                onPressed: () async {
                  await AppDb.instance.saveCompany({
                    'name': nameCtrl.text.trim(),
                    'phone': phoneCtrl.text.trim(),
                    'address': addrCtrl.text.trim(),
                    'tax_no': taxCtrl.text.trim(),
                    'logo_path': logoPath,
                    'print_mode': printMode,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadAll();
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _backupNow() async {
    final path = await AppDb.instance.exportBackupFile();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم حفظ النسخة الاحتياطية: $path')));
    await Share.shareXFiles([XFile(path)], text: 'نسخة احتياطية لنظام رانو المتكامل ERP');
  }

  @override
  Widget build(BuildContext context) {
    final menuItems = [
      'الدليل',
      'بيانات المنشأة',
      'النسخ الاحتياطي',
      'الصلاحيات والمستخدمون',
      'الفروع والمخازن ومراكز التكلفة',
      'الإقفالات والترحيل',
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text('${_company?['name'] ?? 'رانو المتكامل ERP'} — $_section'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'القائمة الرئيسية',
            icon: const Icon(Icons.menu),
            onSelected: (value) async {
              setState(() => _section = value);
              if (value == 'بيانات المنشأة') await _editCompanyDialog();
              if (value == 'النسخ الاحتياطي') await _backupNow();
            },
            itemBuilder: (_) => menuItems
                .map((m) => PopupMenuItem<String>(value: m, child: Text(m)))
                .toList(),
          ),
          IconButton(onPressed: _loadAll, icon: const Icon(Icons.refresh)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addAccountDialog,
        icon: const Icon(Icons.account_tree),
        label: const Text('حساب فرعي'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _accounts.length,
              itemBuilder: (_, i) {
                final a = _accounts[i];
                final locked = (a['is_locked'] as int? ?? 0) == 1;
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text(a['code'].toString())),
                    title: Text(a['name'].toString()),
                    subtitle: Text('النوع: ${a['type']} | الأب: ${a['parent_id'] ?? '-'}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(((a['balance'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)),
                        IconButton(
                          tooltip: locked ? 'فك التوقيف' : 'توقيف الحساب',
                          icon: Icon(locked ? Icons.lock : Icons.lock_open),
                          onPressed: () async {
                            await AppDb.instance.toggleLockAccount(a['id'] as int, locked ? 0 : 1);
                            await _loadAll();
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
