import 'package:synqt_core/synqt_core.dart';

import 'addon.dart';
import 'method_forms.dart';
import 'strings.dart';

/// The payer-facing name of [code] in the phone's language, or null if the sheet does not support it.
String? methodName(String code) => switch (methodForms.where((form) => form.code == code).firstOrNull) {
  final form? => text(form.name),
  null => addonMethods.where((method) => method.code == code).firstOrNull?.name,
};

/// Payer-facing wording (a string key) for SYNQT codes whose own description is meant for the merchant.
String? payerMessageKey(String code) => failureMessages[code];

/// The payer-facing name in the phone's language, for a method the sheet supports.
extension DirectPaymentMethodName on DirectPaymentMethod {
  String get name => methodName(code)!;
}

/// The payer-facing name in the phone's language, or null for methods the sheet does not support.
extension PaymentOptionName on PaymentOption {
  String? get name => methodName(code);
}

/// What to tell the payer, in the phone's language where the SDK has a translation.
extension FailureReasonMessage on FailureReason {
  String get payerMessage => text(payerMessageKey(code) ?? 'synqt_failure_general');
}
