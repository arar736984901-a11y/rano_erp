import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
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
      title: 'Rano ERP',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F5C6E)),
        useMaterial3: true,
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: HomeShell(),
      ),
    );
  }
}

class ErpDatabase {
  ErpDatabase._();
  static final ErpDatabase instance = ErpDatabase._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'rano_erp.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE accounts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            balance REAL NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            party TEXT NOT NULL,
            kind TEXT NOT NULL,
            amount REAL NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.insert('accounts', {'name': 'الصندوق الرئيسي', 'type': 'نقدي', 'balance': 0});
        await db.insert('accounts', {'name': 'المبيعات', 'type': 'إيراد', 'balance': 0});
        await db.insert('accounts', {'name': 'المشتريات', 'type': 'مصروف', 'balance': 0});
      },
    );
    return _db!;
  }

  Future<List>> getAccounts() async {
    final db = await database;
    return db.query('accounts', orderBy: 'id ASC');
  }

  Future<List>> getEntries() async {
    final db = await database;
    return db.query('entries', orderBy: 'id DESC');
  }

  Future<void> addEntry({
    required String title,
    required String party,
    required String kind,
    required double amount,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('entries', {
        'title': title,
        'party': party,
        'kind': kind,
        'amount': amount,
        'created_at': DateTime.now().toIso8601String(),
      });
      final delta = kind == 'قبض' ? amount : -amount;
      await txn.rawUpdate(
        'UPDATE accounts SET balance = balance + ? WHERE id = 1',
        [delta],
      );
    });
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  List> _accounts = [];
  List> _entries = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final accounts = await ErpDatabase.instance.getAccounts();
      final entries = await ErpDatabase.instance.getEntries();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _showAddEntrySheet() async {
    final titleCtrl = TextEditingController();
    final partyCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    String kind = 'قبض';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: StatefulBuilder(
            builder: (ctx, setSheetState) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('إضافة قيد / سند جديد', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: kind,
                  items: const [
                    DropdownMenuItem(value: 'قبض', child: Text('سند قبض (+)')),
                    DropdownMenuItem(value: 'صرف', child: Text('سند صرف (-)')),
                  ],
                  onChanged: (v) => setSheetState(() => kind = v ?? 'قبض'),
                  decoration: const InputDecoration(labelText: 'النوع', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'البيان / الوصف', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: partyCtrl,
                  decoration: const InputDecoration(labelText: 'العميل أو المورد', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المبلغ', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () async {
                    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
                    if (titleCtrl.text.trim().isEmpty || amount <= 0) return;
                    await ErpDatabase.instance.addEntry(
                      title: titleCtrl.text.trim(),
                      party: partyCtrl.text.trim().isEmpty ? 'عام' : partyCtrl.text.trim(),
                      kind: kind,
                      amount: amount,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _reload();
                  },
                  child: const Text('حفظ في SQLite'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cashBalance = _accounts.isNotEmpty
        ? ((_accounts.first['balance'] as num?)?.toDouble() ?? 0.0)
        : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('رانو المتكامل ERP'),
        actions: [
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddEntrySheet,
        icon: const Icon(Icons.add),
        label: const Text('قيد جديد'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('خطأ قاعدة البيانات: $_error'))
              : _index == 0
                  ? _buildDashboard(cashBalance)
                  : _buildEntriesList(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.receipt_long), label: 'القيود'),
        ],
      ),
    );
  }

  Widget _buildDashboard(double cashBalance) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            title: const Text('رصيد الصندوق الرئيسي (SQLite)'),
            subtitle: Text('عدد القيود المسجلة: ${_entries.length}'),
            trailing: Text(
              cashBalance.toStringAsFixed(2),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('الحسابات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ..._accounts.map(
          (acc) => Card(
            child: ListTile(
              title: Text(acc['name'].toString()),
              subtitle: Text(acc['type'].toString()),
              trailing: Text(((acc['balance'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEntriesList() {
    if (_entries.isEmpty) {
      return const Center(child: Text('لا توجد قيود بعد. اضغط "قيد جديد" للبدء.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _entries.length,
      itemBuilder: (context, i) {
        final e = _entries[i];
        return Card(
          child: ListTile(
            title: Text('${e['kind']} - ${e['title']}'),
            subtitle: Text('الطرف: ${e['party']}'),
            trailing: Text(((e['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)),
          ),
        );
      },
    );
  }
}
