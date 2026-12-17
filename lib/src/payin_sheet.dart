import 'package:flutter/widgets.dart';
import 'package:synqt_core/synqt_core_internal.dart';
import 'package:url_launcher/url_launcher.dart';

import 'addon.dart';
import 'method_form.dart';
import 'method_forms.dart';
import 'names.dart';
import 'payment_app.dart';
import 'payment_sheet.dart';

/// Shows the payment sheet and the hosted Payment Web App for a [Payin]. Import `package:synqt_ui/synqt_ui.dart`.
extension PayinSheet on Payin {
  /// Collects the payer's details for [paymentMethodCode] (one of `Synqt.directPaymentMethods`) in a Synqt-branded
  /// bottom sheet over [context], then creates the payin as [create] does. Errors, including SYNQT's field errors, stay
  /// in the sheet so the payer can correct them. Returns null if the payer closes it.
  ///
  /// The bank or provider field lists the banks [availablePaymentOptions] returns for this payin and
  /// [paymentMethodCode] (PAYIN_CREATE allows that call); an optional one is hidden when SYNQT lists none. The summary
  /// names the merchant when the token also allows `GET /merchant-info`. [prefill] is keyed by field path, such as
  /// `emailAddress` or `customerName.lastName`. CARD is offered only with SYNQT's card add-on, for PCI DSS compliant
  /// merchants.
  ///
  /// [onPresented] runs once the sheet is on screen, and [onPaymentStarted] each time a payment is sent to SYNQT (the
  /// details passed the sheet's checks; SYNQT may still refuse them, and then there may be no payin). The future
  /// completes once the sheet has closed.
  ///
  /// Throws [SynqtArgumentException] only for a [paymentMethodCode] the sheet does not support.
  Future<CreatePayinResult?> presentPaymentSheet(
    BuildContext context, {
    required String paymentMethodCode,
    Map<String, String> prefill = const {},
    String? customerIp,
    VoidCallback? onPresented,
    VoidCallback? onPaymentStarted,
  }) async {
    final addon = addonMethods.where((method) => method.code == paymentMethodCode).firstOrNull;
    final form =
        methodForms.where((form) => form.code == paymentMethodCode).firstOrNull ??
        // An add-on's method draws its own fields, so the sheet gets an empty form for it.
        (addon == null
            ? null
            : MethodForm(addon.code, '', const [], build: (_) => throw StateError('built by the add-on'))) ??
        (throw SynqtArgumentException('Unknown paymentMethodCode $paymentMethodCode'));
    final (operators, merchant) = await _sheetContext(form);
    if (!context.mounted) return null;
    final summary = PaymentSummary(
      amount: money.toString(),
      merchant: merchant,
      method: methodName(form.code)!,
      reference: id,
    );
    final model = PaymentSheetModel(
      form: form,
      prefill: prefill,
      operators: operators,
      summary: summary,
      section: addon?.section(this, prefill),
      submit: (method) => create(method, customerIp: customerIp),
      submitJson: (json) => createJsonFor(form.code, json, customerIp: customerIp),
    )..onPaymentStarted = onPaymentStarted ?? () {};
    model.reloadOperators = () => sheetOperators(form);
    return showPaymentSheet(context, model, onPresented: onPresented);
  }

  /// Shows SYNQT's hosted Payment Web App full screen over [context], and completes once the payer reaches
  /// [returnUrl] or closes it. [onPresented] runs once it is on screen. Links to other apps (bank apps, UPI) open
  /// outside it. [paymentMethodCode], [prefill] and [extra] are as for [paymentAppUrl]. Either way, ask [status] where
  /// the payment stands.
  Future<PaymentAppResult> presentPaymentApp(
    BuildContext context, {
    required String merchantCode,
    String? paymentMethodCode,
    Map<String, String> prefill = const {},
    Map<String, String> extra = const {},
    VoidCallback? onPresented,
  }) {
    final url = paymentAppUrl(
      merchantCode: merchantCode,
      paymentMethodCode: paymentMethodCode,
      prefill: prefill,
      extra: extra,
    );
    return showPaymentApp(context, Uri.parse(url), Uri.parse(returnUrl), onPresented: onPresented);
  }

  /// Opens [paymentAppUrl] in the browser and returns whether it opened, not when the payer is done: the payer comes
  /// back through [returnUrl], which must then be a universal link (iOS) or verified App Link (Android) your app
  /// handles. To know when they are done in the app itself, use [presentPaymentApp].
  Future<bool> openPaymentApp({
    required String merchantCode,
    String? paymentMethodCode,
    Map<String, String> prefill = const {},
    Map<String, String> extra = const {},
  }) => launchUrl(
    Uri.parse(
      paymentAppUrl(merchantCode: merchantCode, paymentMethodCode: paymentMethodCode, prefill: prefill, extra: extra),
    ),
    mode: LaunchMode.externalApplication,
  );

  /// Banks and providers for [form]'s bank or provider field (null if they could not be loaded), and the merchant's
  /// name for the summary, which is a nicety: without it the summary leaves that row out.
  Future<(List<PaymentOperator>?, String?)> _sheetContext(MethodForm form) async {
    final needsOperators = form.fields.any(
      (field) => field.kind == FieldKind.paymentOperator || field.kind == FieldKind.provider,
    );
    final operators = needsOperators ? sheetOperators(form) : Future.value(const <PaymentOperator>[]);
    final merchant = _orNull(() async => jsonText(jsonMap((await get('/merchant-info'))['channelInfo'])?['name']));
    return (await operators, await merchant);
  }

  /// SYNQT's banks and providers for [form], empty if it lists none, or null if they could not be loaded. A failed
  /// connection or a SYNQT server error is tried twice more, [retryAfter] apart; a refusal such as 403 is not.
  Future<List<PaymentOperator>?> sheetOperators(
    MethodForm form, {
    Duration retryAfter = const Duration(seconds: 2),
  }) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) await Future<void>.delayed(retryAfter);
      try {
        return (await availablePaymentOptions()).where((option) => option.code == form.code).firstOrNull?.operators ??
            const [];
      } on SynqtApiException catch (error) {
        if (error.httpCode < 500) return null;
      } on Exception {
        // unreachable or timed out: try again
      }
    }
    return null;
  }
}

/// The payment methods the sheet can collect details for. Offer only those [Payin.availablePaymentOptions] also returns.
extension SynqtPaymentMethods on Synqt {
  static List<DirectPaymentMethod> get directPaymentMethods => [
    for (final form in methodForms) DirectPaymentMethod(form.code),
    for (final method in addonMethods) DirectPaymentMethod(method.code),
  ];
}

Future<T?> _orNull<T>(Future<T?> Function() block) async {
  try {
    return await block();
  } on Exception {
    return null;
  }
}
