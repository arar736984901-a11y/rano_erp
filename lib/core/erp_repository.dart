import 'package:sqflite/sqflite.dart';
import 'db_helper.dart';

class ErpRepository {
  ErpRepository._();
  static final ErpRepository instance = ErpRepository._();

  final DbHelper _dbHelper = DbHelper.instance;

  Future<bool> login(String username, String password) async {
    final db = await _dbHelper.database;
    final hash = _dbHelper.hashSecret(password);
    final rows = await db.query(
      'users',
      where: 'username = ? AND password_hash = ? AND is_active = 1',
      whereArgs: [username.trim(), hash],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<List>> getAccounts() async {
    final db = await _dbHelper.database;
    return db.query('accounts', orderBy: 'code ASC');
  }

  Future<int> addParty({
    required String name,
    required String role,
    String? phone,
    String? taxNo,
  }) async {
    final db = await _dbHelper.database;
    return db.insert('parties', {
      'name': name.trim(),
      'role': role,
      'phone': phone?.trim(),
      'tax_no': taxNo?.trim(),
      'balance': 0,
    });
  }

  Future<List>> getParties({String? role}) async {
    final db = await _dbHelper.database;
    if (role != null) {
      return db.query(
        'parties',
        where: 'role = ?',
        whereArgs: [role],
        orderBy: 'name ASC',
      );
    }
    return db.query('parties', orderBy: 'name ASC');
  }

  Future<int> addItem({
    required String sku,
    required String name,
    String unit = 'قطعة',
    double costPrice = 0,
    double sellPrice = 0,
    double stockQty = 0,
  }) async {
    final db = await _dbHelper.database;
    return db.insert('items', {
      'sku': sku.trim(),
      'name': name.trim(),
      'unit': unit.trim(),
      'cost_price': costPrice,
      'sell_price': sellPrice,
      'stock_qty': stockQty,
    });
  }

  Future<List>> getItems() async {
    final db = await _dbHelper.database;
    return db.query('items', orderBy: 'name ASC');
  }

  Future<int> createVoucher({
    required String voucherNo,
    required String voucherType,
    required double amount,
    required String voucherDate,
    int? partyId,
    String paymentMethod = 'CASH',
    String? notes,
  }) async {
    final db = await _dbHelper.database;
    return db.transaction((txn) async {
      final id = await txn.insert('vouchers', {
        'voucher_no': voucherNo,
        'voucher_type': voucherType,
        'party_id': partyId,
        'amount': amount,
        'payment_method': paymentMethod,
        'voucher_date': voucherDate,
        'notes': notes,
      });

      if (partyId != null) {
        final delta = voucherType == 'RECEIPT' ? -amount : amount;
        await txn.rawUpdate(
          'UPDATE parties SET balance = balance + ? WHERE id = ?',
          [delta, partyId],
        );
      }
      return id;
    });
  }

  Future> getDashboardSummary() async {
    final db = await _dbHelper.database;

    double sumQuery(String sql) async {
      final res = await db.rawQuery(sql);
      final val = res.first.values.first;
      return (val as num?)?.toDouble() ?? 0;
    }

    final sales = await sumQuery(
      "SELECT COALESCE(SUM(total), 0) FROM invoices WHERE invoice_type = 'SALE' AND status = 'POSTED'",
    );
    final purchases = await sumQuery(
      "SELECT COALESCE(SUM(total), 0) FROM invoices WHERE invoice_type = 'PURCHASE' AND status = 'POSTED'",
    );
    final receivables = await sumQuery(
      "SELECT COALESCE(SUM(balance), 0) FROM parties WHERE role = 'CUSTOMER'",
    );
    final payables = await sumQuery(
      "SELECT COALESCE(SUM(balance), 0) FROM parties WHERE role = 'SUPPLIER'",
    );

    return {
      'sales': sales,
      'purchases': purchases,
      'receivables': receivables,
      'payables': payables,
    };
  }
}
