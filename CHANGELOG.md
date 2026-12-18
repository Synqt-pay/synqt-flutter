## 0.3.1

- First public release of the Synqt Flutter payment sheet, published on pub.dev as `synqt_ui`. Import it with `package:synqt_ui/synqt_ui.dart`, which also exports the API client from `synqt_core`.
- The API client, models and errors are in `synqt_core`, which has no widgets and can be used without this package.
- Takes Synqt payins (API version 2) on iOS and Android from one Dart codebase, through the direct API or the hosted Payment Web App.
- A Synqt-branded payment sheet that asks the payer only for the details their payment method needs, checks them before anything is sent, and shows the next step (open the payment app, a QR code, or how to pay offline).
- Light and dark mode, screen reader support, and localisable payer-facing text.
- An add-on API (`package:synqt_ui/addon.dart`) that Synqt's card add-on uses to offer CARD to PCI DSS compliant merchants.
