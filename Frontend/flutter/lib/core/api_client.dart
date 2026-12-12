import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

class ApiFailure implements Exception {
  ApiFailure(this.code, this.message, {this.details = const {}, this.requestId, this.retryAfterSeconds, this.statusCode});
  final String code;
  final String message;
  final Map<String, dynamic> details;
  final String? requestId;
  /// Parsed from the `Retry-After` header (exposed via CORS) on 429 responses.
  final int? retryAfterSeconds;
  final int? statusCode;
  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({String baseUrl = ''}) : _baseUrl = baseUrl;
  String _baseUrl;
  String get baseUrl => _baseUrl;
  set baseUrl(String value) => _baseUrl = value.trim().replaceFirst(RegExp(r'/$'), '');
  final _uuid = const Uuid();

  /// Notified of every API failure (used for the global rate-limit countdown).
  void Function(ApiFailure failure)? onFailure;
  String? _lastPosFingerprint;
  String? _lastPosKey;

  Uri _uri(String path, [Map<String, String>? query]) {
    if (_baseUrl.isEmpty) throw ApiFailure('NOT_CONFIGURED', 'Connect the backend in Demo Operations first.');
    final uri = Uri.parse('$_baseUrl/api/v1$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) async {
    final response = await http.get(_uri(path, query));
    return _decode(response);
  }

  Future<Map<String, dynamic>> postEmpty(String path, {Map<String, String>? query}) async => _decode(await http.post(_uri(path, query)));

  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body, {Map<String, String>? headers, Map<String, String>? query}) async {
    final response = await http.post(_uri(path, query), headers: {'Content-Type': 'application/json', ...?headers}, body: jsonEncode(body));
    return _decode(response);
  }

  Future<Map<String, dynamic>> syncPos({required String kitchenId, required List<Map<String, dynamic>> items, String? retryKey}) async {
    final payload = {'kitchen_id': kitchenId, 'items': items};
    final fingerprint = jsonEncode(payload);
    final key = retryKey ?? (fingerprint == _lastPosFingerprint ? _lastPosKey : null) ?? _uuid.v4();
    _lastPosFingerprint = fingerprint;
    _lastPosKey = key;
    try {
      final response = await postJson('/pos/sync', payload, headers: {'Idempotency-Key': key});
      _lastPosFingerprint = null;
      _lastPosKey = null;
      return response;
    } catch (_) {
      rethrow; // Repeating the exact payload reuses the same key after an uncertain outcome.
    }
  }

  Future<Map<String, dynamic>> verifyBin({required String binId, required String signature, String? sampleId, Uint8List? imageBytes, String? fileName}) async {
    final request = http.MultipartRequest('POST', _uri('/scan/$binId/verify', {'sig': signature}));
    if (sampleId != null) {
      request.fields['sample_id'] = sampleId;
    } else if (imageBytes != null) {
      request.files.add(http.MultipartFile.fromBytes('image', imageBytes, filename: fileName ?? 'bin-photo.jpg'));
    } else {
      throw ApiFailure('VALIDATION_ERROR', 'Choose a photo or demo sample.');
    }
    final streamed = await request.send();
    return _decode(await http.Response.fromStream(streamed));
  }

  Future<Map<String, dynamic>> confirmPickup(String binId, String signature) async => _decode(await http.post(_uri('/scan/$binId/pickup', {'sig': signature})));

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> data = {};
    try {
      final parsed = jsonDecode(response.body);
      if (parsed is Map<String, dynamic>) data = parsed;
    } catch (_) {}
    if (response.statusCode >= 400) {
      final error = data['error'] is Map ? Map<String, dynamic>.from(data['error']) : <String, dynamic>{};
      final details = error['details'] is Map ? Map<String, dynamic>.from(error['details']) : <String, dynamic>{};
      final rawRetry = response.headers['retry-after']?.trim() ?? '';
      final parsedRetry = _parseRetryAfterSeconds(rawRetry) ??
          int.tryParse('${details['retry_after'] ?? ''}');
      final rawCode = error['code']?.toString();
      final code = (response.statusCode == 429 && (rawCode == null || rawCode == 'HTTP_ERROR'))
          ? 'RATE_LIMITED'
          : (rawCode ?? 'HTTP_ERROR');
      final failure = ApiFailure(
        code,
        error['message']?.toString() ?? 'Request failed (${response.statusCode}).',
        details: details,
        requestId: error['request_id']?.toString() ?? response.headers['x-request-id'],
        retryAfterSeconds: parsedRetry,
        statusCode: response.statusCode,
      );
      onFailure?.call(failure);
      throw failure;
    }
    return data;
  }

  static int? _parseRetryAfterSeconds(String raw) {
    if (raw.isEmpty) return null;
    final asInt = int.tryParse(raw);
    if (asInt != null) return asInt < 0 ? 0 : asInt;

    // Web-safe RFC 1123 HTTP-date parser (e.g. "Fri, 12 Dec 2026 07:00:00 GMT")
    final match = RegExp(
      r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
    ).firstMatch(raw);
    if (match == null) return null;
    const months = {
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };
    final month = months[match.group(2)!.toLowerCase()];
    if (month == null) return null;
    final day = int.parse(match.group(1)!);
    final year = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6)!);
    final target = DateTime.utc(year, month, day, hour, minute, second);
    final diff = target.difference(DateTime.now().toUtc()).inSeconds;
    return diff < 1 ? 1 : diff;
  }
}
