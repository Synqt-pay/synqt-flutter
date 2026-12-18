<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/synqt-logo-negative.svg">
    <img alt="Synqt" src="docs/images/synqt-logo-positive.svg" width="160">
  </picture>
</p>

# Synqt Flutter payment sheet

Take payments (Synqt payins) in a Flutter app on iOS and Android. The SDK can show a Synqt-branded payment sheet that asks the payer for exactly the details their payment method needs, send the payment, and tell you what to do next. You don't build or maintain any payment forms.

It covers Synqt API version 2 (spec 2.84): the direct API for all payment methods except CARD, and the hosted Payment Web App. CARD comes from a separate card add-on (`synqt_card`), available on request from Synqt to PCI DSS compliant merchants. It is the Flutter counterpart of Synqt's native iOS and Android SDKs: the same API, the same payment sheet, the same field rules and the same wording. One Dart codebase serves both platforms, so there is nothing to port per platform. Where it behaves differently from the native SDKs, [Differences from the native SDKs](#differences-from-the-native-sdks) lists every case.

## How the packages fit together

The Synqt Flutter SDK is three packages, so an app includes only what it uses.

| Package | What it holds | Needs | Use it when |
|---|---|---|---|
| [synqt_core](https://pub.dev/packages/synqt_core) | The API models and client, and nothing else. No UI. The only package that talks to Synqt. | Nothing from Synqt but the API. | You build your own checkout screens, or you only call Synqt from code, such as a service or a background job. |
| **synqt_ui** (this package) | The payment sheet, its forms, strings, colours and fonts, and the hosted Payment Web App view. | Core | You want Synqt to draw the payment sheet. This covers every payment method except CARD. |
| [synqt_card](https://github.com/synqt-pay/synqt-flutter-card) | The card fields only: they draw, check and encrypt the card details. | UI (and so Core) | You are PCI DSS compliant, Synqt has enabled CARD for your merchant account, and you want the sheet to take card payments. |

**Core** is the only package that makes calls to Synqt, so any app that creates payins or reads their status needs it. It works on its own, with no UI and no card code.

**UI** holds only the payment sheet and requires Core. It re-exports Core, so you add only `synqt_ui` and import `package:synqt_ui/synqt_ui.dart`.

**Card** holds only the card fields and requires UI, and so Core. The UI package keeps the header, order summary, Pay button, errors and next steps; Card draws, checks and encrypts the card details and hands them back encrypted. pub brings UI and Core with it. Use the same release of all three. Card is available on request from Synqt to PCI DSS compliant merchants. An app without it contains no card code, and neither Core nor UI ever sees a card number.

### Which package do I need?

| You want to | Add | You get |
|---|---|---|
| Call Synqt from your own code: your own checkout screens, or a service or job with no screen | `synqt_core` only | The models and the API client. No UI and no card code. |
| Let Synqt draw the payment sheet for your payers | `synqt_ui` (pub brings Core with it) | The payment sheet and the Payment Web App view, for every payment method except CARD. |
| Take card payments in the payment sheet | `synqt_ui` and `synqt_card` (pub brings UI and Core with it) | The sheet, plus the card fields. Card is for PCI DSS compliant merchants, on request from Synqt. |

There are three stacks: Core alone, Core with UI, and Core with UI and Card. Every stack includes Core, because only Core talks to Synqt. UI and Card hold only their own part and always need the package below them, so UI cannot be used without Core, and Card cannot be used without UI. There is no card-only setup, and no card package without the sheet. You can start with Core alone and add UI, then Card, later without changing your Core calls. Always use the same release of every package you add.

<!--
## Screenshots

| Payment sheet (phone, light) | Payment sheet (phone, dark) | Payment sheet (tablet) |
|---|---|---|
| ![Payment sheet on a phone, light](docs/screenshots/payment-sheet-phone-light.png) | ![Payment sheet on a phone, dark](docs/screenshots/payment-sheet-phone-dark.png) | ![Payment sheet on a tablet](docs/screenshots/payment-sheet-tablet-light.png) |

| Next step (QR code) | Pay offline (How to pay) | Field error |
|---|---|---|
| ![Next step with a QR code](docs/screenshots/next-step-qr.png) | ![How to pay offline](docs/screenshots/pay-offline.png) | ![A field error from Synqt](docs/screenshots/field-error.png) |
-->

## Requirements

- Flutter 3.38 or later (Dart 3.10). iOS 13 and Android 7.0 (API 24) or later, the minimums of `webview_flutter` and `url_launcher`. It has been run on iOS 27 and Android 17 only.
- A backend of your own that mints a Synqt token for each order. The app never holds the merchant's private key or secret key.

Dependencies: `http`, `url_launcher`, `webview_flutter` and `flutter_svg`, all published by the Flutter team or its core maintainers.

## Integrating the SDK, step by step

Steps 1 and 2 happen once; steps 3 to 7 happen for every order.

### 1. Install the SDK

The payment sheet is published on pub.dev as `synqt_ui`. Add it to your app:

```sh
flutter pub add synqt_ui
```

or add it to your `pubspec.yaml` yourself and run `flutter pub get`:

```yaml
dependencies:
  synqt_ui: ^0.1.0
```

`synqt_ui` brings `synqt_core`, the API client, and re-exports it, so this one import is all the sheet needs. An app that only calls the API, without the sheet, can depend on `synqt_core` alone; it has no widgets and needs no Flutter UI packages. To upgrade, run `flutter pub upgrade synqt_ui`. The package brings its own fonts, strings and icons. On Android, make sure your app's main `AndroidManifest.xml` (not only the debug one) has `<uses-permission android:name="android.permission.INTERNET"/>`. Nothing goes in your iOS `Info.plist`.

Apps that ship the SDK must include the Phosphor Icons MIT notice and the Instrument Sans OFL notice in `THIRD_PARTY_NOTICES.md`, for example on an acknowledgements screen. Flutter's own `LicensePage` does not pick these up.

### 2. Add a token endpoint to your backend

This is the same for every Synqt SDK. In short: your backend creates a payin ID that is new for this attempt (letters, digits, `_` and `-`, at most 250 characters), calls `POST /auth-tokens-by-action` with action `PAYIN_CREATE` and the order's `money`, signed with the merchant's private key in `X-SIGNATURE`, and returns the token, payin ID and amount to the app. The Synqt examples repo's `scripts/sandbox-token.sh` is a working example of the signing. Never return a token with wildcard operations to an app.

### 3. Create the payin in the app

```dart
import 'package:synqt_ui/synqt_ui.dart';

final payin = Synqt(SynqtEnvironment.sandbox).payin(
  token: response.token,
  payinId: response.payinId,
  money: Money(amount: '1250.00', currencyCode: 'ZAR'), // the same amount and currency as the token
  returnUrl: 'https://shop.example.com/payment/return', // https, see "Other ways to pay"
  callbackUrl: 'https://shop.example.com/synqt/callback', // your backend, step 7
);
```

This makes no network call. `payin()` throws `SynqtArgumentException` if the payin ID is malformed, and `Money(...)` throws it if the amount isn't decimal text. The amount is kept as text; it goes through a `double` only when written into the JSON request, which is exact to 15 significant digits. Use `SynqtEnvironment.sandbox` while testing and `.live` for real payments.

### 4. Choose the payment method

```dart
final offered = await payin.availablePaymentOptions();
final supported = SynqtPaymentMethods.directPaymentMethods.map((m) => m.code).toSet();
final choices = offered.where((o) => supported.contains(o.code)).toList();
```

Show `choices` in your own checkout, using `option.name` as the payer-facing name. If your checkout only offers one method, skip this and pass its code, such as `'CAPITEC_PAY'`, in step 5.

### 5. Show the payment sheet

```dart
final result = await payin.presentPaymentSheet(
  context,
  paymentMethodCode: methodCode,
  prefill: {
    'emailAddress': email,
    'customerName.firstName': firstName,
    'customerName.lastName': lastName,
  },
  onPresented: () { /* the sheet is on screen */ },
  onPaymentStarted: () { /* details sent to Synqt: start showing progress, step 6 */ },
);
switch (result) {
  case null: break;                  // the payer closed the sheet without paying
  case InstructionsResult(): break;  // the sheet already showed the next step; go to step 6
  case RedirectResult(:final httpMethod, :final url, :final formData): break; // open url, see below
}
```

Pass in `prefill` whatever your app already knows about the payer. The sheet hides those fields, and pays straight away when nothing mandatory is left to ask. See [The payment sheet](#the-payment-sheet).

A `RedirectResult` means the payer finishes on a bank's page. For `httpMethod` GET, open `url` with `url_launcher` or a web view. For POST, submit `formData` to it as an HTML form, for example by loading a self-submitting form into a `WebViewController` with `loadHtmlString`.

To skip the sheet and use Synqt's hosted Payment Web App instead, call `presentPaymentApp` here; see [Other ways to pay](#other-ways-to-pay).

### 6. Show the payer where the payment stands

Once `onPaymentStarted` has run (or the Payment Web App has opened), poll `payin.status()` every few seconds until it is final:

```dart
final s = await payin.status();
switch (s.status) {
  case PayinState.success:
    showPaid(); // fulfil only from step 7
  case PayinState.failed || PayinState.refused:
    showError(s.failureReason?.payerMessage);
  case PayinState.processing || PayinState.unknown:
    break; // keep polling
}
```

Stop polling when the payer leaves the screen or `s.status.isFinal` is true. Before the payment is created, `status()` throws `SynqtApiException` with HTTP 410.

### 7. Confirm the payment on your backend

Synqt posts `{"idEntity":"order-1042-1"}` to your `callbackUrl` on every status change. Reply 200 at once, then call `GET /payins/order-1042-1` from your backend and fulfil the order only when `process.status` is `SUCCESS` and the amount matches. The callback carries no status and no signature, and the app's view of the status is not proof of payment.

### 8. Go live

Switch to `SynqtEnvironment.live` and your live merchant credentials, test one real payment per method you offer on both an iPhone and an Android phone, and work through [Security and compliance](#security-and-compliance).

## The payment sheet

`presentPaymentSheet` shows a modal bottom sheet with the same content and behaviour as the native SDKs' sheets, apart from the details listed under [What the payer sees](#what-the-payer-sees): the Synqt wordmark, an order summary (amount due, payment method, reference, and the merchant name if the token allows `GET /merchant-info`), one plain-language field per detail the method needs grouped into sections, the right keyboard for each field, checks on length and format before anything is sent, a menu of the banks or providers Synqt returns for this payin, a Pay button with the amount, and a processing screen with the Synqt Orbit loader. The loader is drawn natively from the designer's Lottie file and holds still when the phone's animations are turned off.

Only the close button or the system back gesture closes the sheet, never a tap outside it or a swipe down, and neither works while a payment is being sent. Prefilled fields that pass their checks are hidden; when every mandatory field is prefilled, the sheet pays straight away. If Synqt refuses a value, the form comes back with the error under that field. Screen readers announce every error as it appears.

For methods the payer finishes in another app (Zapper, SnapScan, UPI and others), the sheet stays open and shows the next step: an "Open Zapper" button, the QR code, the amount, the reference and a live countdown. The method's app opens by itself once if it is installed: the https link is opened only in a non-browser app (a universal link on iOS, an App Link on Android), then on the app's own URL scheme where one is known (SnapScan). If no app takes it, the button opens the link in the browser. For Pay offline the next step is "How to pay": the one-time reference, the bank account to transfer to with copy buttons, and the "Before you pay" notice.

The sheet follows the phone's light or dark setting, also when it changes while the sheet is open, even when the app forces a theme of its own. Text grows with the phone's text size, and at the largest sizes the summary and account details stack each label above its value.

What the app hears from the sheet, in order: `onPresented` once it is on screen (after the SDK has fetched the bank list and merchant name), `onPaymentStarted` each time details pass the sheet's checks and go to Synqt, then the returned future completes once the sheet has closed: null if the payer closed it without paying, otherwise the result. Dart futures cannot be cancelled, so to close the sheet from code, pop its route; the future then completes with the accepted result, or null.

## Other ways to pay

**Build the payment method yourself.** Every method is a subclass of the sealed `PaymentMethod`, named after the spec's schema (`CapitecPayMethod`, `ZapperQrMethod` and the rest), and its required fields are required parameters. Types several methods use, such as `Account` and `PersonName`, are shared, so `create` checks the parts the method needs before sending and throws `SynqtArgumentException` naming the missing or unexpected field:

```dart
final result = await payin.create(const CapitecPayMethod(
  phoneNumber: '0821234567',
  customerName: PersonName(lastName: 'Doe'),
));
```

Retrying `create` after a network failure is safe: if Synqt already has the payin, the SDK fetches it instead of creating another.

**Use Synqt's hosted Payment Web App** when you don't want any payment UI in the app:

```dart
final result = await payin.presentPaymentApp(context, merchantCode: 'MID',
    paymentMethodCode: 'CAPITEC_PAY',          // optional: open on this method
    prefill: {'phoneNumber': '+27821234567'}); // optional: the payer can still edit it
switch (result) {
  case PaymentAppReturned(:final url):
    break; // the Payment Web App sent the payer to returnUrl; url carries what it added
  case PaymentAppClosed():
    break; // the payer closed it first
}
final status = await payin.status(); // either way, ask where the payment stands
```

`presentPaymentApp` shows the Payment Web App full screen in a web view, with a Close button, and completes when the payer reaches `returnUrl` (same host and path, any query) or closes it. Back (on iOS, a swipe from the edge) steps back a page, and closes it from the first page. Links to bank and payment apps open outside it. To use the browser instead, `openPaymentApp(merchantCode:)` returns once the browser has the page; the payer then comes back through `returnUrl`, which must be a universal link (iOS) or verified App Link (Android) your app handles. `prefill` uses the Payment Web App's parameter names, not the sheet's field paths: `phoneNumber`, `emailAddress`, `accountName`, `accountNumber`, `upiId`, `idCustomer`, `governmentId`, `passportNumber`, `postalCode`, `city`, `district`.

## API reference

| Type or call | What it does |
|---|---|
| `Synqt(environment, client: = null)` | The entry point for one environment. Pass your own `http.Client` to control timeouts, proxies or pinning. |
| `SynqtEnvironment` | `.sandbox` or `.live`, with `apiBaseUrl` and `paymentAppBaseUrl`. |
| `synqt.payin(token:payinId:money:returnUrl:callbackUrl:)` | One order's `Payin`. Throws `SynqtArgumentException` for a malformed ID. |
| `Money(amount:currencyCode:)` | An amount as decimal text such as `'1250.00'`. `toString()` is the house format, such as `R1,250.00`. |
| `payin.availablePaymentOptions(segmentCode:)` | `List<PaymentOption>`: `code`, `operators`, `segmentCode` and `name` (null for methods the sheet doesn't support). |
| `SynqtPaymentMethods.directPaymentMethods` | The methods the sheet can collect details for, each with `code` and `name`. |
| `synqt.paymentOperators(token:)` | Every bank and provider Synqt knows. Needs a token with `GET /payment-operators`, which `PAYIN_CREATE` tokens lack. |
| `payin.presentPaymentSheet(context, paymentMethodCode:, prefill:, customerIp:, onPresented:, onPaymentStarted:)` | The Synqt payment sheet. Completes with `CreatePayinResult?`. |
| `payin.create(paymentMethod, customerIp:)` | Your own UI: send a `PaymentMethod` you built. Returns `CreatePayinResult`. |
| `payin.presentPaymentApp(context, merchantCode:, paymentMethodCode:, prefill:, extra:, onPresented:)` | The Payment Web App in a full-screen web view. Completes with `PaymentAppReturned` or `PaymentAppClosed`. |
| `payin.openPaymentApp(...)`, `payin.paymentAppUrl(...)` | The Payment Web App in the browser, or its URL for a web view of your own. |
| `RedirectResult(httpMethod, url, formData)` | Send the payer to `url`. |
| `InstructionsResult(paymentMethod, nextStep)` | The payer finishes elsewhere. `paymentMethod` is Synqt's full `PaymentMethodResponse` (`CapitecPayResponse` and the rest, or `UnknownPaymentMethodResponse`); `nextStep` gathers `appLink`, `qrCodeImageUrl`, `qrCodeData`, `amountToPay`, `reference`, `expiresAt` and `payInto`. |
| `payin.setExternalReference(reference)` | Sends the payer's bank or UTR reference, for methods that need it. |
| `payin.status()` | `PayinStatus`: `status` (a `PayinState`, with `isFinal`), `requested`, `fee`, `isTest`, `failureReason` (with `payerMessage`), `paymentMethod`, `createdAt`, `processedAt`. |
| `SynqtApiException` | Synqt refused the request: `httpCode` and `errors` (`code`, `field`, `description`). Never contains the raw response, because Synqt echoes what the payer typed in it. |
| `SynqtArgumentException` | Something the app passed can't be sent: `message`, and `path` naming the field. |
| `http.ClientException`, `TimeoutException` | Network failures. A call times out if the response hasn't started within 30 seconds. |

A payment method response that doesn't fit its model reads as `UnknownPaymentMethodResponse` rather than failing, so a payin Synqt has created never surfaces as an error; `nextStep` is read separately and still works. A payin ID can be used once: calling `create` again with the same ID and method is a safe retry, but with another method it throws HTTP 409 `PAYIN_ALREADY_STARTED`.

**Match your own screens (optional).** The sheet's building blocks are public: `SynqtCard`, `SynqtTextField` (with a `SynqtKeyboard`), `SynqtDropdown`, `SynqtButton` (`SynqtButtonKind.primary`, `.accent`, `.outline`), `SynqtErrorBanner`, `SynqtLogo`, `SynqtIconView`, the colour tokens `SynqtColors` (`SynqtColors.of(context)`, `.light`, `.dark`, `.magenta`, `.aqua`) and `synqtFont(size, weight:)` for Instrument Sans.

## Translations

Every piece of text the SDK shows a payer is a translated string keyed by the Android SDK's resource names, so one translation serves all three SDKs:

- `lib/src/l10n/sheet_strings_en.dart`: the sheet's own text (headings, buttons, next-step, error and failure messages), with the same wording in every Synqt SDK.
- `lib/src/l10n/form_strings_en.dart`: method names, field labels, hints, validation messages and tile questions, generated with the code that uses it (see below).

To add a language, copy both files to `<language>` versions (for example `sheet_strings_af.dart`), translate the text keeping the keys and the `%1$s` and `%1$d` placeholders, and list them in `lib/src/strings.dart`. The sheet follows the phone's language; a string with no translation falls back to English. Synqt's own error descriptions and bank or provider names stay in English, as they come from Synqt's servers.

## Security and compliance

- Never put the merchant's private key or secret key in an app. Tokens come from your backend, one per order, locked to the amount.
- Only your backend's own status check proves a payment. The return URL, the sheet closing and `payin.status()` do not.
- This SDK has no card code. CARD is offered only with the separate card add-on, for PCI DSS compliant merchants, which draws, checks and encrypts the card fields itself. The generated `CardMethod` has no raw card number field. The add-on uses this SDK's add-on API (`package:synqt_ui/addon.dart`), which apps never need.
- Payment details include personal information (ID numbers, account numbers, phone numbers, emails) covered by POPIA. Don't log requests, responses or `SynqtApiException` descriptions alongside customer data.
- The iOS SDK ships an Apple privacy manifest. A Flutter package cannot add one to the host app, so apps using this SDK on iOS must declare the same data types in their own `PrivacyInfo.xcprivacy`: copy the categories from the iOS SDK's `Sources/SynqtSDK/Resources/PrivacyInfo.xcprivacy`. The same applies to the Google Play data safety form.

## Differences from the native SDKs

The Synqt calls, the payment methods and their fields, the field rules, the wording, the sheet's screens and the next steps are the same in all three SDKs. Everything that differs is listed here.

### What the app calls

| | iOS | Android | Flutter |
|---|---|---|---|
| Amount type | `Decimal` | `BigDecimal` | `String` of decimal text, such as `'1250.00'`. `Money(...)` throws `SynqtArgumentException` if it isn't one, a check the native types make unnecessary |
| When a hand-built `PaymentMethod` is checked | At `create`, `SynqtArgumentError` | When you construct it, `IllegalArgumentException` | At `create`, `SynqtArgumentException` |
| Synqt refused the request | `SynqtAPIError` | `SynqtException`, an `IOException`, so `catch (e: IOException)` catches it too | `SynqtApiException`, not an `http.ClientException`, so catch both |
| Network failure | `URLError` | `IOException` | `http.ClientException`, or `TimeoutException` |
| Timeout | 30 s per request | 15 s to connect, 30 s to read | 30 s until the response starts. The body is then read with no time limit of the SDK's own |
| Your own HTTP stack | `URLSession` | Not replaceable | `http.Client` |
| Payer-facing names and failure messages | `name`, `payerMessage` | `name(context)`, `payerMessage(context)` | `name`, `payerMessage`, with no context |
| Payment Web App options | `paymentMethodCode`, `prefill` and `extra` | `extra` only, so you add `optionsAvailable` and `allowCustomerDataChange` yourself | As iOS |
| Payment Web App link | Amount without trailing zeros (`1250`), a space as `%20`, and an `extra` key repeated after a built-in one of the same name | Amount as given (`1250.00`), a space as `+`, and an `extra` key replaces a built-in one | As iOS |
| Spotting the return URL | When the web view asks to load it | When the web view asks to load it | Also when the page's URL changes without a load request, as some platforms don't ask about every navigation |
| `intent:` links in the Payment Web App | Not used on iOS | Opened as the intent, in the app it names | Opened as the link it stands for (`intent://pay#Intent;scheme=upi;end` opens `upi://pay`) in any app that claims that scheme. The named app and extras are dropped, and a link with no scheme does nothing |
| `PayinStatus.requested` when Synqt leaves it out | `Money(0, "")` | `Money(0, "")` | null |
| Comparing results | `Equatable` | Data classes | No `==`: compare the fields |
| When `onPresented` runs | After the slide-in | When the dialog shows. With every field prefilled, `onPaymentStarted` runs first | After the first frame, while the sheet slides in |
| `openPaymentApp` returns | Whether Safari opened it | Nothing | Whether the browser opened it |
| Closing the sheet or Payment Web App from code | Cancel the `Task`. The call returns nil (or `.closed`), even if Synqt already accepted the payment | Cancel the coroutine | Dart futures can't be cancelled, so pop the route. The future completes with the accepted result if there is one, else null (or `PaymentAppClosed`) |

### What the payer sees

| | iOS | Android | Flutter |
|---|---|---|---|
| Sheet frame | The system form sheet, with a grabber | 24dp corners, a drag handle on phones, at most 92% of the screen high, 60% dim behind | 16 corners, no handle, as high as the status bar allows, Material's dim behind. On a tablet (600 or wider on the shorter side), a centred card 640 wide, as on Android |
| Largest text sizes | Summary and account rows stack each label above its value. Icons grow with the text | Rows stay side by side. Icons stay the same size | As iOS. Rows stack from 1.6 times the normal size |
| Light or dark changing while the sheet is open | Followed live from iOS 17. On iOS 15 and 16, only when the app becomes active again | Followed live | Followed live |
| Errors and screen readers | Every error is announced, and so is the "copied" message | Field errors are announced. The error banner (errors not tied to a field) is not | Every error is announced, and so is the "copied" message |
| Closing the sheet | Close button only | Close button or Back | As the native sheets: close button only on iOS, close button or Back on Android. Never a tap outside or a swipe down, and not while a payment is being sent |
| Back in the Payment Web App | Close button only | Back steps back through its pages, and closes it from the first page | As Android. On iOS, a swipe from the edge also steps back a page |
| Opening the method's app (Zapper, SnapScan) | A universal link, then the app's own URL scheme | Opens the link in the Zapper or SnapScan package if it is installed, then tries the QR data. Other methods' apps (UPI and the like) do not open by themselves. The SDK's manifest declares both packages | Opens the https link in any installed app that claims it rather than a browser (an App Link on Android, a universal link on iOS), then tries the app's own URL scheme. Nothing goes in your manifest |
| Copy confirmation | The SDK's own "copied" message | Android's own confirmation from Android 13, the SDK's message below 13 | The SDK's own message on both, so Android 13 and later shows two |
| Font | Instrument Sans | Instrument Sans from Android 8.0, the system font below | Instrument Sans on every version |
| Language | The phone's language, through `.lproj` files | The app's language, through string resources (per-app language settings apply) | The phone's language, read from the system. It ignores the `locale` your `MaterialApp` sets |

### What the host app looks after

| | iOS | Android | Flutter |
|---|---|---|---|
| Lifecycle | A modal view controller | The sheet and Payment Web App are SDK activities that keep their state through rotation, appearance, font size and language changes | Routes on your app's navigator. They keep their state through rotation and appearance changes, because Flutter's activity template handles those itself (keep its `configChanges`). If Android stops the app while the payer is in another app, the app restarts without the sheet and the future never completes, so check `payin.status()` when your app starts again |
| Permissions and package visibility | None | Declared in the SDK's manifest | Add `INTERNET` to your app's main `AndroidManifest.xml` |
| Privacy declarations | Ships `PrivacyInfo.xcprivacy` | Google Play data safety form, filled in by the app | A Flutter package can't add a privacy manifest. Declare the same categories in your own `PrivacyInfo.xcprivacy` and on the Play data safety form |
| Third-party code in your app | None | AndroidX Annotation and kotlinx-coroutines | `http`, `url_launcher`, `webview_flutter` and `flutter_svg`, and their platform plugins |
| Adding a language | Add `.lproj` files | Add `values-<language>` folders | Add two Dart files and list them in `lib/src/strings.dart`, which is a code change |
| Building blocks for your own screens | SwiftUI views | `SynqtUI` view factories | Flutter widgets, plus `SynqtLogo` and `SynqtIconView` |

## Generated code and the Synqt API version

The payment method models (`flutter-core/lib/src/payment_methods.dart`), the sheet's fields (`lib/src/method_forms.dart`), all of the sheet's text (`lib/src/l10n/form_strings_en.dart` and `sheet_strings_en.dart`), the colours (`lib/src/ui/colors.dart`) and the shared field test cases (`test/field_cases_test.dart`) follow Synqt's OpenAPI spec. CARD's raw card number fields are left out of this SDK, as they put the app in PCI DSS scope; only the card add-on has them.

They follow Synqt API 2.84. A new Synqt API version arrives as a new SDK release, and every Synqt SDK moves to the same version together, so they all ask payers for the same things in the same words.

Dart has no nested types, so where the other SDKs say `PaymentMethod.Account` or `PaymentMethodResponse.Account`, this one says `Account` and `AccountResponse`.

The Android README describes the South African mandatory fields, the "at least one of" tiles and the ID or passport question.

## Tests

`test/` covers the forms and their SA rules, error wording, the sheet's behaviour, the loader's keyframes, the bank list and the add-on API, against a mock client where it makes calls. The models, the client and the payin flow are tested in `flutter-core`. Run them with `flutter test`.

## Running the example app

The example app lives in the [synqt-examples](https://github.com/synqt-pay/synqt-examples) repo, under `flutter/`. By default it uses the released package; to try changes in this checkout, clone that repo next to this one and switch it to local mode (its README has the steps).

## Licence

The SDK is licensed under the Apache License, Version 2.0: see `LICENSE` and `NOTICE`. It bundles the Instrument Sans typeface (SIL Open Font License 1.1) and Phosphor icons (MIT); their notices are in `THIRD_PARTY_NOTICES.md`, and `fonts/InstrumentSans-OFL.txt` has the font licence in full.

