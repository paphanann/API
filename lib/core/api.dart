import 'package:http/browser_client.dart';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import 'config.dart';
import 'json_util.dart';
import '../models/models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class Api {
  static String? token;

  static Uri _u(String path, [Map<String, String>? query]) {
    return Uri.parse('$apiUrl$path').replace(queryParameters: query);
  }

  static Map<String, String> _headers({bool json = false}) {
    return {
      if (json) 'Content-Type': 'application/json',
      if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Future<void> logout() async {
    if (token == null || token!.isEmpty) return;

    final res = await _send(
      http.post(_u('/api/auth/logout'), headers: _headers(json: true)),
    );

    if (res.statusCode != 200 && res.statusCode != 401) {
      throw ApiException(
        'ไม่สามารถยกเลิก Session ได้',
        statusCode: res.statusCode,
      );
    }
  }

  static Future<http.Response> _send(Future<http.Response> req) async {
    try {
      return await req;
    } catch (_) {
      throw ApiException('เชื่อมต่อ Backend ไม่ได้ ที่ $apiUrl');
    }
  }

  static String _backendMessage(http.Response res) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        for (final key in [
          'message',
          'Message',
          'error',
          'Error',
          'detail',
          'Detail',
        ]) {
          final v = decoded[key];
          if (v != null && v.toString().trim().isNotEmpty)
            return v.toString().trim();
        }
      }
    } catch (_) {}
    return 'Backend ตอบ ${res.statusCode}';
  }

  static Future<dynamic> _json(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(_backendMessage(res), statusCode: res.statusCode);
    }
    if (res.body.isEmpty) return Future.value(null);
    try {
      return Future.value(jsonDecode(res.body));
    } catch (_) {
      return Future.value(null);
    }
  }

  static List<dynamic> _list(dynamic json) {
    if (json is List) return json;
    if (json is Map) {
      for (final key in [
        'data',
        'connections',
        'orders',
        'logs',
        'items',
        'result',
        'products',
        'inventory',
        'stocks',
        'warehouses',
        'transfers',
        'stockTransfers',
        'rows',
        'value',
        'list',
        'users',
        'accounts',
      ]) {
        final v = json[key];
        if (v is List) return v;
        if (v is Map) {
          for (final innerKey in [
            'data',
            'items',
            'products',
            'rows',
            'list',
            'result',
          ]) {
            final inner = v[innerKey];
            if (inner is List) return inner;
          }
        }
      }
    }
    return const [];
  }

  static Future<void> checkHealth() async {
    final res = await _send(http.get(_u('/api/health'), headers: _headers()));
    await _json(res);
  }

  static Future<List<SyncRow>> getSyncLogs({
    DateTime? from,
    DateTime? to,
  }) async {
    final query = <String, String>{};

    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';

    if (from != null) query['from'] = day(from);
    if (to != null) query['to'] = day(to);

    final res = await _send(
      http.get(
        _u('/api/sync/logs', query.isEmpty ? null : query),
        headers: _headers(),
      ),
    );

    final rows = _list(await _json(res));

    return [
      for (final row in rows)
        if (row is Map) SyncRow.fromApi(Map<String, dynamic>.from(row)),
    ];
  }

  static Future<DashData> getDashboard({
    DateTime? from,
    DateTime? to,
    String? platform,
    String? shopId,
  }) async {
    final query = <String, String>{};
    if (platform != null && platform.isNotEmpty) query['platform'] = platform;
    if (shopId != null && shopId.isNotEmpty && shopId != '-')
      query['shopId'] = shopId;
    if (from != null && to != null) {
      String day(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      query['from'] = day(from);
      query['to'] = day(to);
    }
    final res = await _send(
      http.get(
        _u('/api/dashboard', query.isEmpty ? null : query),
        headers: _headers(),
      ),
    );
    if (res.statusCode == 404) return DashData.empty();
    final data = await _json(res);
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      final nested = pick(map, [
        'data',
        'Data',
        'result',
        'Result',
        'dashboard',
        'Dashboard',
      ]);
      if (nested is Map)
        return DashData.fromApi(Map<String, dynamic>.from(nested));
      return DashData.fromApi(map);
    }
    return DashData.empty();
  }

  static Future<DashData> dashboardFromLive() async {
    final chunks = await Future.wait([
      getOrders(platform: Channel.shopee.apiPlatform),
      getOrders(platform: Channel.tiktok.apiPlatform),
      getOrders(platform: Channel.lazada.apiPlatform),
      getConnections(),
    ]);
    return DashData.fromLive(
      orders: [
        ...chunks[0] as List<Order>,
        ...chunks[1] as List<Order>,
        ...chunks[2] as List<Order>,
      ],
      shops: chunks[3] as List<ShopConn>,
    );
  }

  static Future<List<StockRow>> getInventory({
    String? warehouse,
    String? platform,
  }) async {
    final query = <String, String>{};
    if (warehouse != null && warehouse.isNotEmpty)
      query['warehouse'] = warehouse;
    if (platform != null && platform.isNotEmpty) query['platform'] = platform;
    final q = query.isEmpty ? null : query;

    final res = await _send(
      http.get(_u('/api/inventory', q), headers: _headers()),
    );
    final rows = _list(await _json(res));
    return [
      for (final row in rows)
        if (row is Map) StockRow.fromApi(Map<String, dynamic>.from(row)),
    ];
  }

  static Future<void> saveWarehouseMap({
    required String sapWhsCode,
    String? platform,
    String? shopId,
    String? warehouseId,
  }) async {
    final body = jsonEncode({
      'sapWhsCode': sapWhsCode,
      if (platform != null && platform.isNotEmpty) 'platform': platform,
      if (shopId != null && shopId.isNotEmpty && shopId != '-')
        'shopId': shopId,
      if (warehouseId != null && warehouseId.isNotEmpty && warehouseId != '-')
        'warehouseId': warehouseId,
    });
    for (final path in [
      '/api/inventory/mapping',
      '/api/warehouses/map',
      '/api/inventory/map',
    ]) {
      try {
        final res = await _send(
          http.put(_u(path), headers: _headers(json: true), body: body),
        );
        if (res.statusCode == 404) continue;
        await _json(res);
        return;
      } on ApiException catch (e) {
        if (e.statusCode == 404) continue;
        rethrow;
      }
    }
  }

  static Future<List<StockTransfer>> getStockTransfers() async {
    for (final path in [
      '/api/stock-transfers',
      '/api/inventory/transfers',
      '/api/transfers',
    ]) {
      try {
        final res = await _send(http.get(_u(path), headers: _headers()));
        if (res.statusCode == 404) continue;
        final rows = _list(await _json(res));
        return [
          for (final row in rows)
            if (row is Map)
              StockTransfer.fromApi(Map<String, dynamic>.from(row)),
        ];
      } on ApiException catch (e) {
        if (e.statusCode == 404) continue;
        rethrow;
      }
    }
    return [];
  }

  static Future<StockTransfer> createStockTransfer({
    required String fromWarehouseId,
    required String toWarehouseId,
    required List<StockTransferLine> items,
    String note = '',
    String documentNo = '',
    String referenceNo = '',
    String requestedBy = '',
    DateTime? dueDate,
    DateTime? createdAt,
    String? platform,
  }) async {
    final ref = referenceNo.isNotEmpty ? referenceNo : documentNo;
    final created = createdAt ?? DateTime.now();
    final body = jsonEncode({
      'fromWarehouseId': fromWarehouseId,
      'toWarehouseId': toWarehouseId,
      'note': note,
      'reason': note,
      'comments': note,
      if (documentNo.isNotEmpty) 'documentNo': documentNo,
      if (ref.isNotEmpty) 'referenceNo': ref,
      if (ref.isNotEmpty) 'numAtCard': ref,
      if (requestedBy.isNotEmpty) 'requestedBy': requestedBy,
      if (dueDate != null) 'dueDate': dueDate.toIso8601String(),
      'createdAt': created.toIso8601String(),
      if (platform != null && platform.isNotEmpty) 'platform': platform,
      'items': [for (final i in items) i.toJson()],
    });
    ApiException? last;
    for (final path in [
      '/api/stock-transfers',
      '/api/inventory/transfers',
      '/api/transfers',
    ]) {
      try {
        final res = await _send(
          http.post(_u(path), headers: _headers(json: true), body: body),
        );
        if (res.statusCode == 404) continue;
        final data = await _json(res);
        if (data is Map) {
          final row = StockTransfer.fromApi(Map<String, dynamic>.from(data));
          return row.hasClock ? row : row.copyWith(createdAt: created);
        }
        return StockTransfer(
          id: documentNo.isEmpty ? '-' : documentNo,
          fromWarehouseId: fromWarehouseId,
          toWarehouseId: toWarehouseId,
          items: items,
          note: note,
          status: 'success',
          createdAt: created,
          dueDate: dueDate,
          referenceNo: ref,
          requestedBy: requestedBy,
          platform: platform ?? '',
        );
      } on ApiException catch (e) {
        if (e.statusCode == 404) {
          last = e;
          continue;
        }
        rethrow;
      }
    }
    throw last ?? ApiException('ไม่สามารถสร้างรายการโอนสต็อกได้');
  }

  static Future<List<Product>> getProducts({String? platform}) async {
    final query = platform == null || platform.isEmpty
        ? null
        : {'platform': platform};
    final res = await _send(
      http.get(_u('/api/products', query), headers: _headers()),
    );
    final rows = _list(await _json(res));
    return Product.fromApiList(rows);
  }

  static Future<AppSettings> getSettings() async {
    final res = await _send(http.get(_u('/api/settings'), headers: _headers()));
    final data = await _json(res);
    if (data is Map)
      return AppSettings.fromApi(Map<String, dynamic>.from(data));
    return AppSettings.blank();
  }

  static Future<void> saveSettings(
    AppSettings settings, {
    String? password,
    bool clearPassword = false,
  }) async {
    final res = await _send(
      http.put(
        _u('/api/settings'),
        headers: _headers(json: true),
        body: jsonEncode(
          settings.toJson(password: password, clearPassword: clearPassword),
        ),
      ),
    );
    await _json(res);
  }

  static Future<List<Map<String, dynamic>>> getSapItems() async {
    final res = await _send(
      http.get(_u('/api/settings/sap-items'), headers: _headers()),
    );
    final data = await _json(res);
    if (data is Map) {
      final rows = pick(Map<String, dynamic>.from(data), [
        'items',
        'Items',
        'data',
        'Data',
      ]);
      if (rows is List) {
        return [
          for (final row in rows)
            if (row is Map) Map<String, dynamic>.from(row),
        ];
      }
    }
    if (data is List) {
      return [
        for (final row in data)
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    }
    return const [];
  }

  static Future<ErpOptions> getErpOptions() async {
    final res = await _send(
      http.get(_u('/api/settings/erp-options'), headers: _headers()),
    );
    if (res.statusCode == 404) return const ErpOptions();
    final data = await _json(res);
    if (data is Map) return ErpOptions.fromApi(Map<String, dynamic>.from(data));
    return const ErpOptions();
  }

  static Future<ErpTestResult> testErp(
    AppSettings settings, {
    String? password,
  }) async {
    final res = await _send(
      http.post(
        _u('/api/settings/test-erp'),
        headers: _headers(json: true),
        body: jsonEncode(settings.toJson(password: password)),
      ),
    );
    final data = await _json(res);
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      final nested = pick(map, ['data', 'Data', 'result', 'Result']);
      final extra = nested is Map ? Map<String, dynamic>.from(nested) : map;
      return ErpTestResult(
        message: pickStr(map, ['message', 'Message'], or: 'เชื่อมต่อสำเร็จ'),
        databases: parseSapDatabases(
          pick(extra, [
                'databases',
                'Databases',
                'companies',
                'Companies',
                'companyDatabases',
              ]) ??
              pick(map, [
                'databases',
                'Databases',
                'companies',
                'Companies',
                'companyDatabases',
              ]),
        ),
      );
    }
    return const ErpTestResult();
  }

  static Future<List<StaffUser>> getUsers() async {
    final res = await _send(http.get(_u('/api/users'), headers: _headers()));
    final rows = _list(await _json(res));
    return [
      for (final row in rows)
        if (row is Map) StaffUser.fromApi(Map<String, dynamic>.from(row)),
    ];
  }

  static Future<StaffUser> saveUser(StaffUser user, {String? password}) async {
    final creating = user.id.isEmpty || user.id == '-';
    final body = jsonEncode(user.toJson(password: password));
    ApiException? last;
    for (final base in ['/api/users', '/api/settings/users']) {
      try {
        final uri = creating
            ? _u(base)
            : _u('$base/${Uri.encodeComponent(user.apiKey)}');
        final res = await _send(
          creating
              ? http.post(uri, headers: _headers(json: true), body: body)
              : http.put(uri, headers: _headers(json: true), body: body),
        );
        if (res.statusCode == 404) continue;
        final data = await _json(res);
        if (data is Map)
          return StaffUser.fromApi(Map<String, dynamic>.from(data));
        return user;
      } on ApiException catch (e) {
        if (e.statusCode == 404) {
          last = e;
          continue;
        }
        rethrow;
      }
    }
    throw last ?? ApiException('ไม่สามารถบันทึกผู้ใช้งานได้');
  }

  static Future<void> deleteUser(StaffUser user) async {
    ApiException? last;
    for (final base in ['/api/users', '/api/settings/users']) {
      try {
        final res = await _send(
          http.delete(
            _u('$base/${Uri.encodeComponent(user.apiKey)}'),
            headers: _headers(),
          ),
        );
        if (res.statusCode == 404) continue;
        await _json(res);
        return;
      } on ApiException catch (e) {
        if (e.statusCode == 404) {
          last = e;
          continue;
        }
        rethrow;
      }
    }
    throw last ?? ApiException('ไม่สามารถลบผู้ใช้งานได้');
  }

  static Future<List<ShopConn>> getConnections() async {
    final res = await _send(
      http.get(_u('/api/connections'), headers: _headers()),
    );
    final rows = _list(await _json(res));
    return [
      for (final row in rows)
        if (row is Map) ShopConn.fromApi(Map<String, dynamic>.from(row)),
    ];
  }

  static Future<Order?> getOrder(String id) async {
    try {
      final res = await _send(
        http.get(
          _u('/api/orders/${Uri.encodeComponent(id)}'),
          headers: _headers(),
        ),
      );
      if (res.statusCode == 404) return null;
      final data = await _json(res);
      if (data is! Map) return null;
      final map = Map<String, dynamic>.from(data);
      final nested = pick(map, [
        'data',
        'Data',
        'order',
        'Order',
        'result',
        'Result',
      ]);
      if (nested is Map)
        return Order.fromApi(Map<String, dynamic>.from(nested));
      return Order.fromApi(map);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  static Future<List<Order>> getOrders({
    String? platform,
    String? shopId,
    DateTime? from,
    DateTime? to,
  }) async {
    final query = <String, String>{};
    if (platform != null && platform.isNotEmpty) query['platform'] = platform;
    if (shopId != null && shopId.isNotEmpty && shopId != '-')
      query['shopId'] = shopId;
    if (from != null && to != null) {
      String day(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      query['from'] = day(from);
      query['to'] = day(to);
    }
    final res = await _send(
      http.get(
        _u('/api/orders', query.isEmpty ? null : query),
        headers: _headers(),
      ),
    );
    final rows = _list(await _json(res));
    final fallback = ChannelX.fromApi(platform);
    final out = <Order>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row is Map) {
        final map = row is Map<String, dynamic>
            ? row
            : Map<String, dynamic>.from(row);
        out.add(Order.fromApi(map, fallbackChannel: fallback, listOnly: true));
      }
      if (i > 0 && i % 80 == 0) await Future<void>.delayed(Duration.zero);
    }
    return out;
  }

  static Future<({List<Order> items, int total})> getOrdersPage({
    String? platform,
    String? shopId,
    String? status,
    String? sap,
    String? q,
    String? tr,
    bool wide = false,
    bool links = false,
    DateTime? from,
    DateTime? to,
    int page = 1,
    int pageSize = 20,
  }) async {
    final query = <String, String>{'page': '$page', 'pageSize': '$pageSize'};
    if (platform != null && platform.isNotEmpty) query['platform'] = platform;
    if (shopId != null && shopId.isNotEmpty && shopId != '-')
      query['shopId'] = shopId;
    if (status != null && status.isNotEmpty && status != 'all')
      query['status'] = status;
    if (sap != null && sap.isNotEmpty && sap != 'all') query['sap'] = sap;
    final text = q?.trim() ?? '';
    if (text.isNotEmpty) query['q'] = text;
    if (tr != null && tr.isNotEmpty && tr != 'all') query['tr'] = tr;
    if (wide) query['wide'] = '1';
    if (links) query['links'] = '1';
    if (from != null && to != null) {
      String day(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      query['from'] = day(from);
      query['to'] = day(to);
    }
    final res = await _send(
      http.get(_u('/api/orders', query), headers: _headers()),
    );
    final data = await _json(res);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    final raw = map['items'] ?? map['Items'] ?? map['rows'] ?? map['Rows'];
    final rows = raw is List ? raw : const [];
    final totalRaw = map['total'] ?? map['Total'] ?? rows.length;
    final total = totalRaw is num
        ? totalRaw.toInt()
        : int.tryParse('$totalRaw') ?? rows.length;
    final fallback = ChannelX.fromApi(platform);
    final items = <Order>[];
    for (final row in rows) {
      if (row is Map) {
        final item = row is Map<String, dynamic>
            ? row
            : Map<String, dynamic>.from(row);
        items.add(
          Order.fromApi(item, fallbackChannel: fallback, listOnly: true),
        );
      }
    }
    return (items: items, total: total);
  }

  static Future<void> postSalesOrder(String orderId) async {
    final res = await _send(
      http.post(
        _u('/api/orders/${Uri.encodeComponent(orderId)}/sales-order'),
        headers: _headers(json: true),
      ),
    );
    await _json(res);
  }

  static Future<void> syncPlatform(Channel channel) async {
    final res = await _send(
      http.post(
        _u('/api/sync/${channel.apiSlug}'),
        headers: _headers(json: true),
      ),
    );
    await _json(res);
  }

  static Future<Map<String, dynamic>> syncJob(String jobId) async {
    final res = await _send(
      http.get(
        _u('/api/sync/jobs/${Uri.encodeComponent(jobId)}'),
        headers: _headers(),
      ),
    );
    final data = await _json(res);
    if (data is Map) return Map<String, dynamic>.from(data);
    return {};
  }

  static Future<Map<String, dynamic>> syncNow({bool force = false}) async {
    final res = await _send(
      http.post(
        _u('/api/sync/now', force ? {'force': '1'} : {'incremental': '1'}),
        headers: _headers(json: true),
        body: force ? '{}' : '{"incremental":true}',
      ),
    );
    final data = await _json(res);
    if (data is Map) return Map<String, dynamic>.from(data);
    return {'success': true};
  }

  /// ต้องใช้ location.href ไม่ใช่ fetch — Shopee จะพาไป Authorize แล้วเด้งกลับ Backend
  static const oauthReturnKey = 'pass_oauth_return';

  static bool get pendingOAuthReturn {
    final v = web.window.localStorage.getItem(oauthReturnKey);
    return v != null && v.isNotEmpty;
  }

  static void clearOAuthReturn() {
    web.window.localStorage.removeItem(oauthReturnKey);
  }

  static Future<void> connectPlatform(Channel channel) async {
    final client = BrowserClient()..withCredentials = true;

    try {
      final res = await _send(
        client.post(
          _u('/api/connections/${channel.apiSlug}/oauth-start'),
          headers: _headers(json: true),
        ),
      );

      if (res.statusCode != 200) {
        throw ApiException(
          'ไม่สามารถเริ่มเชื่อมต่อร้านค้าได้',
          statusCode: res.statusCode,
        );
      }

      final data = await _json(res);

      if (data is! Map) {
        throw ApiException('ข้อมูลการเชื่อมต่อไม่ถูกต้อง');
      }

      final authorizationUrl = data['authorizationUrl']?.toString() ?? '';

      if (authorizationUrl.isEmpty) {
        throw ApiException('ไม่พบ URL สำหรับเชื่อมต่อร้านค้า');
      }

      web.window.localStorage.setItem(oauthReturnKey, channel.apiSlug);

      web.window.location.href = authorizationUrl;
    } finally {
      client.close();
    }
  }

  static Future<String> removeShop(Channel channel, {String? shopId}) async {
    final id = (shopId ?? '').trim();
    final res = await _send(
      http.post(
        _u('/api/connections/${channel.apiSlug}/remove'),
        headers: _headers(json: true),
        body: jsonEncode({if (id.isNotEmpty && id != '-') 'shopId': id}),
      ),
    );
    final data = await _json(res);
    if (data is Map) {
      final msg = pickStr(Map<String, dynamic>.from(data), [
        'message',
        'Message',
      ], or: '');
      if (msg.isNotEmpty && msg != '-') return msg;
    }
    return 'ลบร้านค้าออกจากระบบ PASS แล้ว';
  }

  static Future<String> disconnectPlatform(
    Channel channel, {
    String? shopId,
  }) async {
    final id = (shopId ?? '').trim();
    final res = await _send(
      http.post(
        _u('/api/connections/${channel.apiSlug}/disconnect'),
        headers: _headers(json: true),
        body: jsonEncode({if (id.isNotEmpty && id != '-') 'shopId': id}),
      ),
    );
    final data = await _json(res);
    if (data is Map) {
      final msg = pickStr(Map<String, dynamic>.from(data), [
        'message',
        'Message',
      ], or: '');
      if (msg.isNotEmpty && msg != '-') return msg;
    }
    return 'ยกเลิกการเชื่อมต่อ ${channel.label} แล้ว';
  }

  static String roleFromToken(String? token) {
    if (token == null || token.isEmpty) return '';
    final parts = token.split('.');
    if (parts.length < 2) return '';
    try {
      var payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      final pad = (4 - payload.length % 4) % 4;
      payload += '=' * pad;
      final data = jsonDecode(utf8.decode(base64.decode(payload)));
      if (data is! Map) return '';
      return pickRole(Map<String, dynamic>.from(data));
    } catch (_) {
      return '';
    }
  }

  static Future<String> lookupRole({required List<String> identities}) async {
    final ids = {
      for (final x in identities)
        if (x.trim().isNotEmpty && x != '-') x.trim().toLowerCase(),
    };

    if (ids.isEmpty) return '';
    try {
      final users = await getUsers();
      for (final u in users) {
        final keys = {
          u.email.trim().toLowerCase(),
          u.name.trim().toLowerCase(),
          u.id.trim().toLowerCase(),
        };
        if (keys.intersection(ids).isEmpty) continue;
        if (u.role.isNotEmpty && u.role != '-') return u.role;
      }
    } catch (_) {}
    return '';
  }

  /// ตรวจผู้ใช้จากฐานข้อมูลผ่าน Backend เท่านั้น
  static Future<AuthUser> login({
    required String email,
    required String password,
  }) async {
    final body = jsonEncode({
      'email': email,
      'username': email,
      'password': password,
    });
    var res = await _send(
      http.post(
        _u('/api/auth/login'),
        headers: _headers(json: true),
        body: body,
      ),
    );
    if (res.statusCode == 404) {
      res = await _send(
        http.post(_u('/api/login'), headers: _headers(json: true), body: body),
      );
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      final msg = _backendMessage(res);
      throw ApiException(
        msg.startsWith('Backend ตอบ') ? 'อีเมลหรือรหัสผ่านไม่ถูกต้อง' : msg,
        statusCode: res.statusCode,
      );
    }
    final data = await _json(res);
    if (data is! Map) {
      throw ApiException('รูปแบบข้อมูลล็อกอินไม่ถูกต้อง');
    }
    final map = Map<String, dynamic>.from(data);
    final nested = pick(map, ['user', 'User', 'data', 'Data']);
    final user = nested is Map ? Map<String, dynamic>.from(nested) : map;
    var name = pickStr(user, [
      'Name',
      'name',
      'FullName',
      'DisplayName',
      'displayName',
    ], or: '');
    if (name == '-') name = '';
    var role = pickRole(user);
    if (role.isEmpty) role = pickRole(map);
    if (role.isEmpty)
      role = roleFromToken(
        pickStr(map, [
          'Token',
          'token',
          'accessToken',
          'access_token',
          'jwt',
        ], or: ''),
      );
    return AuthUser(
      email: pickStr(user, [
        'Email',
        'email',
        'Username',
        'username',
      ], or: email),
      name: name,
      token: pickStr(map, [
        'Token',
        'token',
        'accessToken',
        'access_token',
        'jwt',
      ], or: ''),
      role: role,
    );
  }
}
