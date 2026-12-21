import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();
  static Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'rano_erp.db');
    return openDatabase(
      path,
      version: 1,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
    );
  }

  String hashSecret(String input) {
    return sha256.convert(utf8.encode(input)).toString();
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT UNIQUE NOT NULL,
        password_hash TEXT NOT NULL,
        role TEXT NOT NULL DEFAULT 'ADMIN',
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT UNIQUE NOT NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        parent_code TEXT,
        balance REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE parties (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        role TEXT NOT NULL,
        phone TEXT,
        tax_no TEXT,
        balance REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sku TEXT UNIQUE NOT NULL,
        name TEXT NOT NULL,
        unit TEXT NOT NULL DEFAULT 'قطعة',
        cost_price REAL NOT NULL DEFAULT 0,
        sell_price REAL NOT NULL DEFAULT 0,
        stock_qty REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE journal_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_no TEXT UNIQUE NOT NULL,
        entry_date TEXT NOT NULL,
        reference TEXT,
        description TEXT,
        total_debit REAL NOT NULL,
        total_credit REAL NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE journal_lines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL,
        account_id INTEGER NOT NULL,
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0,
        FOREIGN KEY(entry_id) REFERENCES journal_entries(id) ON DELETE CASCADE,
        FOREIGN KEY(account_id) REFERENCES accounts(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_no TEXT UNIQUE NOT NULL,
        invoice_type TEXT NOT NULL,
        party_id INTEGER,
        invoice_date TEXT NOT NULL,
        subtotal REAL NOT NULL DEFAULT 0,
        tax REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        total REAL NOT NULL DEFAULT 0,
        paid_amount REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'POSTED',
        FOREIGN KEY(party_id) REFERENCES parties(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE invoice_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        qty REAL NOT NULL,
        unit_price REAL NOT NULL,
        line_total REAL NOT NULL,
        FOREIGN KEY(invoice_id) REFERENCES invoices(id) ON DELETE CASCADE,
        FOREIGN KEY(item_id) REFERENCES items(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE vouchers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        voucher_no TEXT UNIQUE NOT NULL,
        voucher_type TEXT NOT NULL,
        party_id INTEGER,
        amount REAL NOT NULL,
        payment_method TEXT NOT NULL DEFAULT 'CASH',
        voucher_date TEXT NOT NULL,
        notes TEXT,
        FOREIGN KEY(party_id) REFERENCES parties(id)
      )
    ''');

    await _seedInitialData(db);
  }

  Future<void> _seedInitialData(Database db) async {
    await db.insert('users', {
      'username': 'admin',
      'password_hash': hashSecret('1234'),
      'role': 'ADMIN',
      'is_active': 1,
    });

    final defaultAccounts = [
      {'code': '101', 'name': 'الصندوق الرئيسي', 'type': 'ASSET', 'parent_code': '100'},
      {'code': '102', 'name': 'البنك', 'type': 'ASSET', 'parent_code': '100'},
      {'code': '110', 'name': 'العملاء (المدينون)', 'type': 'ASSET', 'parent_code': '100'},
      {'code': '120', 'name': 'المخزون', 'type': 'ASSET', 'parent_code': '100'},
      {'code': '201', 'name': 'الموردون (الدائنون)', 'type': 'LIABILITY', 'parent_code': '200'},
      {'code': '210', 'name': 'ضريبة القيمة المضافة المستحقة', 'type': 'LIABILITY', 'parent_code': '200'},
      {'code': '301', 'name': 'رأس المال', 'type': 'EQUITY', 'parent_code': '300'},
      {'code': '401', 'name': 'إيرادات المبيعات', 'type': 'REVENUE', 'parent_code': '400'},
      {'code': '501', 'name': 'تكلفة البضاعة المباعة', 'type': 'EXPENSE', 'parent_code': '500'},
      {'code': '502', 'name': 'المصروفات التشغيلية', 'type': 'EXPENSE', 'parent_code': '500'},
    ];

    for (final acc in defaultAccounts) {
      await db.insert('accounts', acc, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<int> postBalancedJournalEntry({
    required String entryNo,
    required String entryDate,
    required List> lines,
    String? reference,
    String? description,
  }) async {
    double totalDebit = 0;
    double totalCredit = 0;

    for (final line in lines) {
      totalDebit += (line['debit'] as num?)?.toDouble() ?? 0;
      totalCredit += (line['credit'] as num?)?.toDouble() ?? 0;
    }

    if ((totalDebit - totalCredit).abs() > 0.001 || totalDebit <= 0) {
      throw ArgumentError('القيد غير متوازن: المدين يجب أن يساوي الدائن.');
    }

    final db = await database;
    return db.transaction((txn) async {
      final entryId = await txn.insert('journal_entries', {
        'entry_no': entryNo,
        'entry_date': entryDate,
        'reference': reference,
        'description': description,
        'total_debit': totalDebit,
        'total_credit': totalCredit,
        'created_at': DateTime.now().toIso8601String(),
      });

      for (final line in lines) {
        final accountId = line['account_id'] as int;
        final debit = (line['debit'] as num?)?.toDouble() ?? 0;
        final credit = (line['credit'] as num?)?.toDouble() ?? 0;

        await txn.insert('journal_lines', {
          'entry_id': entryId,
          'account_id': accountId,
          'debit': debit,
          'credit': credit,
        });

        await txn.rawUpdate(
          'UPDATE accounts SET balance = balance + ? - ? WHERE id = ?',
          [debit, credit, accountId],
        );
      }

      return entryId;
    });
  }
}
