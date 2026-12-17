/// SYNQT's payment sheet, hosted Payment Web App and the design they share. Re-exports synqt_core, which it needs, so an
/// app that shows the sheet imports only this library. Start with [Payin.presentPaymentSheet]; see README.md.
library;

export 'package:synqt_core/synqt_core.dart';

export 'src/names.dart' show DirectPaymentMethodName, FailureReasonMessage, PaymentOptionName;
export 'src/payin_sheet.dart' show PayinSheet, SynqtPaymentMethods;
export 'src/payment_app.dart' show PaymentAppClosed, PaymentAppResult, PaymentAppReturned;
export 'src/ui/theme.dart' show SynqtBrightness, SynqtColors, synqtFont;
export 'src/ui/widgets.dart'
    show
        SynqtButton,
        SynqtButtonKind,
        SynqtCard,
        SynqtDropdown,
        SynqtErrorBanner,
        SynqtIcon,
        SynqtIconView,
        SynqtKeyboard,
        SynqtLogo,
        SynqtTextField;
