import 'package:beepgo_customer/gui/languages/language_constants.dart';
import 'package:beepgo_customer/gui/widgets/in_app_banner.dart';
import 'package:beepgo_customer/model/promo_code.dart';
import 'package:beepgo_customer/utils/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Promo code box shared by every checkout: type and apply, or see the applied code and remove it.
class PromoCodeCard extends StatefulWidget {
  final AppliedPromoCode? applied;

  /// Asks the server about a code for the booking on screen; throws [PromoCodeError].
  final Future<AppliedPromoCode> Function(String code) check;
  final ValueChanged<AppliedPromoCode?> onChanged;
  final String Function(double amount) formatAmount;
  final bool enabled;

  const PromoCodeCard({
    super.key,
    required this.applied,
    required this.check,
    required this.onChanged,
    required this.formatAmount,
    this.enabled = true,
  });

  @override
  State<PromoCodeCard> createState() => PromoCodeCardState();
}

class PromoCodeCardState extends State<PromoCodeCard> {
  final TextEditingController _controller = TextEditingController();
  bool _checking = false;
  String? _refusedCode;
  // stays under the field until the customer edits the code
  String? _errorText;
  // a newer check or a removal makes the answer of an older one worthless
  int _request = 0;

  bool get checking => _checking;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _apply(String code) async {
    final request = ++_request;
    setState(() {
      _checking = true;
      _errorText = null;
    });
    AppliedPromoCode? promo;
    PromoCodeError? error;
    try {
      promo = await widget.check(code);
    } on PromoCodeError catch (e) {
      error = e;
    } catch (_) {
      error = const PromoCodeError(0, null, '');
    }
    if (!mounted || request != _request) return;
    setState(() {
      _checking = false;
      _refusedCode = error == null ? null : code;
      if (promo != null) _controller.clear();
    });
    widget.onChanged(promo);
    if (error != null) {
      _controller.text = code;
      _showError(error);
    }
  }

  void _submit() {
    final code = _controller.text.trim();
    if (code.isEmpty || _checking || !widget.enabled) return;
    FocusScope.of(context).unfocus();
    _apply(code);
  }

  /// The booking changed (seats, stops, plan): price the applied code again.
  void recheck() {
    final code = widget.applied?.code;
    if (code == null) return;
    widget.onChanged(null);
    _apply(code);
  }

  /// True when the pay button has a code to check first (see [readyToPay]).
  bool get hasCode => _checking || widget.applied != null || _controller.text.trim().isNotEmpty;

  /// Called by the pay button before anything is paid. False stops the payment: the code was refused
  /// (the customer is told why) or the total changed and must be seen first. A code the customer was
  /// already told about does not block paying the full price.
  Future<bool> readyToPay({bool recheckApplied = true}) async {
    if (_checking) return false;
    final applied = widget.applied;
    if (applied == null) {
      final code = _controller.text.trim();
      if (code.isEmpty || code == _refusedCode) return true;
      FocusScope.of(context).unfocus();
      await _apply(code);
      return false;
    }
    if (!recheckApplied) return true;

    // still valid right now? it may have expired or run out since it was applied
    final request = ++_request;
    setState(() => _checking = true);
    AppliedPromoCode? promo;
    PromoCodeError? error;
    try {
      promo = await widget.check(applied.code);
    } on PromoCodeError catch (e) {
      error = e;
    } catch (_) {}
    if (!mounted || request != _request) return false;
    setState(() => _checking = false);
    if (error != null && PromoCodeError.isPromoReason(error.code)) {
      refuse(error);
      return false;
    }
    if (promo != null && promo.discount != applied.discount) {
      widget.onChanged(promo);
      final isRtl = Localizations.localeOf(context).languageCode == 'ar';
      InAppBanner.show(
        title: isRtl ? 'تغيرت قيمة الخصم' : 'The discount changed',
        message: isRtl ? 'راجع الإجمالي الجديد ثم أكد مرة أخرى.' : 'Check the new total, then confirm again.',
        type: InAppBannerType.warning,
      );
      return false;
    }
    // no answer about the code (connection): the server checks it again with the payment itself
    return true;
  }

  void _showError(PromoCodeError error) {
    final text = error.text(Localizations.localeOf(context).languageCode == 'ar');
    setState(() => _errorText = text);
    InAppBanner.show(title: text, type: InAppBannerType.error);
  }

  /// The server refused the code while paying: put it back in the field and say why.
  void refuse(PromoCodeError error) {
    final code = widget.applied?.code ?? '';
    _request++;
    setState(() {
      _checking = false;
      _refusedCode = code;
      _controller.text = code;
    });
    widget.onChanged(null);
    _showError(error);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: const Color(0xFFEFF2F6)),
      ),
      child: widget.applied != null
          ? _buildApplied(widget.applied!)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildField(),
                if (_errorText != null) _buildError(_errorText!),
              ],
            ),
    );
  }

  Widget _buildField() {
    final isRtl = Localizations.localeOf(context).languageCode == 'ar';
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            enabled: widget.enabled && !_checking,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w600, color: AppTheme.primary),
            decoration: InputDecoration(
              hintText: translation(context)?.enterPromoCode ?? (isRtl ? 'أدخل كود الخصم' : 'Enter Promo Code'),
              hintStyle: TextStyle(color: const Color(0xFF5B6B82), fontSize: 13.sp),
              border: InputBorder.none,
              prefixIcon: Icon(Icons.local_offer_outlined, color: AppTheme.primary, size: 20.sp),
            ),
          ),
        ),
        SizedBox(width: 10.w),
        SizedBox(
          height: 40.h,
          child: ElevatedButton(
            onPressed: widget.enabled && !_checking ? _submit : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.gold,
              disabledBackgroundColor: AppTheme.gold.withValues(alpha: 0.5),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.r)),
              elevation: 0,
            ),
            child: _checking
                ? SizedBox(
                    width: 16.r,
                    height: 16.r,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : Text(
                    translation(context)?.apply ?? (isRtl ? 'تطبيق' : 'Apply'),
                    style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildError(String text) {
    return Padding(
      padding: EdgeInsets.only(top: 8.h),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: AppTheme.error, size: 18.sp),
          SizedBox(width: 6.w),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: AppTheme.error),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApplied(AppliedPromoCode promo) {
    final isRtl = Localizations.localeOf(context).languageCode == 'ar';
    final saved = widget.formatAmount(promo.discount);
    return Row(
      children: [
        SizedBox(width: 4.w),
        Icon(Icons.check_circle_rounded, color: AppTheme.success, size: 22.sp),
        SizedBox(width: 10.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                promo.code,
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: AppTheme.primary),
              ),
              SizedBox(height: 2.h),
              Text(
                isRtl ? 'وفرت $saved' : 'You save $saved',
                style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w600, color: AppTheme.success),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: widget.enabled ? () => widget.onChanged(null) : null,
          child: Text(
            isRtl ? 'إزالة' : 'Remove',
            style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: const Color(0xFF5B6B82)),
          ),
        ),
      ],
    );
  }
}
