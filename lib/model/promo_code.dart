/// A promo code the server accepted for the booking on screen.
class AppliedPromoCode {
  final String code;
  final double priceBefore;
  final double discount;
  final double priceAfter;

  const AppliedPromoCode({
    required this.code,
    required this.priceBefore,
    required this.discount,
    required this.priceAfter,
  });

  factory AppliedPromoCode.fromJson(Map<String, dynamic> json) {
    double number(String key) => double.tryParse(json[key]?.toString() ?? '') ?? 0.0;
    return AppliedPromoCode(
      code: json['code']?.toString() ?? '',
      priceBefore: number('price_before'),
      discount: number('discount'),
      priceAfter: number('price_after'),
    );
  }
}

/// Why a promo code was refused. [code] is the server's PROMO_* reason.
class PromoCodeError implements Exception {
  final int status;
  final String? code;
  final String message;

  const PromoCodeError(this.status, this.code, this.message);

  static bool isPromoReason(Object? code) => code?.toString().startsWith('PROMO_') ?? false;

  /// Text for the customer in the app language.
  String text(bool isRtl) {
    switch (code) {
      case 'PROMO_INVALID':
        return isRtl ? 'كود الخصم غير صحيح.' : 'This promo code is not valid.';
      case 'PROMO_NOT_STARTED':
        return isRtl ? 'كود الخصم لم يبدأ بعد.' : 'This promo code has not started yet.';
      case 'PROMO_EXPIRED':
        return isRtl ? 'انتهت صلاحية كود الخصم.' : 'This promo code has expired.';
      case 'PROMO_TRIPS_ONLY':
        return isRtl ? 'كود الخصم للرحلات فقط.' : 'This promo code is for trips only.';
      case 'PROMO_SUBSCRIPTIONS_ONLY':
        return isRtl ? 'كود الخصم للاشتراكات فقط.' : 'This promo code is for subscriptions only.';
      case 'PROMO_MIN_AMOUNT':
        return isRtl ? message : 'The booking total is below the minimum for this promo code.';
      case 'PROMO_ALREADY_USED':
        return isRtl ? 'استخدمت كود الخصم هذا من قبل.' : 'You have already used this promo code.';
      case 'PROMO_USED_UP':
        return isRtl ? 'اكتمل عدد مرات استخدام كود الخصم.' : 'This promo code has been fully used.';
      case 'PROMO_NOT_APPLICABLE':
        return isRtl ? 'كود الخصم لا ينطبق على هذا الحجز.' : 'This promo code does not apply to this booking.';
      case 'PROMO_CHANGED':
        return isRtl ? 'تغيرت قيمة كود الخصم، طبّق الكود مرة أخرى.' : 'The promo code value changed. Apply it again.';
      case 'PROMO_UNAVAILABLE':
        return isRtl ? 'أكواد الخصم غير متاحة حالياً.' : 'Promo codes are not available right now.';
    }
    if (status == 404 && (message.isEmpty || message.toLowerCase().contains('route'))) {
      return isRtl ? 'أكواد الخصم غير متاحة حالياً.' : 'Promo codes are not available right now.';
    }
    if (status == 429) {
      return isRtl ? 'محاولات كثيرة، انتظر دقيقة ثم حاول مرة أخرى.' : 'Too many tries. Wait a minute, then try again.';
    }
    if (isRtl && status >= 400 && status < 500 && message.isNotEmpty) return message;
    return isRtl ? 'تعذر تطبيق كود الخصم. حاول مرة أخرى.' : 'Could not apply the promo code. Try again.';
  }

  @override
  String toString() => message;
}
