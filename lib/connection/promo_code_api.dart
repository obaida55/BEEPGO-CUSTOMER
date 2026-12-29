import 'dart:async';
import 'dart:convert';

import 'package:beepgo_customer/connection/all_apis.dart';
import 'package:beepgo_customer/model/constant.dart';
import 'package:beepgo_customer/model/promo_code.dart';
import 'package:http/http.dart' as http;

/// Asks the server what a promo code takes off this booking. The code is checked again on payment.
class PromoCodeApi {
  final String token;
  final http.Client? client;

  const PromoCodeApi(this.token, {this.client});

  Future<AppliedPromoCode> check(String code, Map<String, Object?> booking) async {
    final Uri uri = AllApis().getFullUrl('api/promo-codes/check');
    final body = {...booking, 'coupon_code': code}..removeWhere((_, v) => v == null);
    final http.Response response;
    try {
      response = await (client?.post ?? http.post)(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      ).timeout(Duration(seconds: Constant.timeOut));
    } catch (_) {
      throw const PromoCodeError(0, null, '');
    }
    Object? payload;
    try {
      payload = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw PromoCodeError(response.statusCode, null, '');
    }
    if (response.statusCode == 200 && payload is Map && payload['data'] is Map) {
      return AppliedPromoCode.fromJson(Map<String, dynamic>.from(payload['data'] as Map));
    }
    throw PromoCodeError(
      response.statusCode,
      payload is Map ? payload['code']?.toString() : null,
      payload is Map ? (payload['message']?.toString() ?? '') : '',
    );
  }
}
