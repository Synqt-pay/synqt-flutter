import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:synqt_core/synqt_core_internal.dart';
import 'package:synqt_ui/src/method_forms.dart';
import 'package:synqt_ui/src/payment_app.dart';
import 'package:synqt_ui/src/method_form.dart';
import 'package:synqt_ui/src/payment_sheet_model.dart';
import 'package:synqt_ui/src/strings.dart';
import 'package:synqt_ui/src/ui/widgets.dart';
import 'package:synqt_ui/synqt_ui.dart';

Payin payin([String id = 'order-1', http.Client? client]) => Synqt(SynqtEnvironment.sandbox, client: client).payin(
  token: 'a.b+c',
  payinId: id,
  money: Money(amount: '12.30', currencyCode: 'ZAR'),
  returnUrl: 'https://x.io/return',
  callbackUrl: 'https://x.io/cb',
);

Map<String, Object?> json(String text) => jsonDecode(text) as Map<String, Object?>;

void main() {
  test('sheet messages for other errors', () {
    expect(payinErrors(SynqtApiException(406, parseErrors('{"code":"SYSTEM","description":null}'))), [
      const PayinError(
        null,
        'SYNQT could not process this payment (SYSTEM). Try again later or choose another method.',
      ),
    ]);
    expect(parseErrors('<html>'), isEmpty);
    expect(payinErrors(const SynqtApiException(406)).map((error) => error.text), [
      'The payment could not be created (HTTP 406).',
    ]);
    expect(const SynqtApiException(401).toString(), 'SYNQT HTTP 401');
    expect(
      payinErrors(
        const SynqtApiException(406, [
          SynqtErrorReason(code: 'PAYMENT_PROCESS_ERROR', description: 'For the merchant'),
        ]),
      ).map((error) => error.text),
      [
        'Something went wrong while processing your payment. Please try again, or choose another payment method. If it keeps happening, contact the merchant. (PAYMENT_PROCESS_ERROR)',
      ],
    );
    expect(payinErrors(const SynqtApiException(406, [SynqtErrorReason(code: 'NEW_CODE')])).map((error) => error.text), [
      'Your payment could not be completed. Please try again, or choose another payment method. (NEW_CODE)',
    ]);
  });

  test('every key the sheet uses has English text', () {
    // Keys passed to text('…') in the sources, so a typo shows up here rather than as a raw key in front of a payer.
    final keys = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .expand(
          (file) =>
              RegExp(r"""text\('(synqt_[a-z0-9_]+)'""").allMatches(file.readAsStringSync()).map((match) => match[1]!),
        )
        .toSet();
    expect(keys, isNotEmpty);
    expect(keys.where((key) => !hasText(key)), isEmpty);
  });

  PaymentSheetModel sheet(
    String code,
    Map<String, String> prefill, {
    required Future<CreatePayinResult> Function(PaymentMethod) submit,
  }) => PaymentSheetModel(
    form: methodForms.firstWhere((form) => form.code == code),
    prefill: prefill,
    operators: const [],
    summary: const PaymentSummary(amount: 'R1.00', merchant: null, method: 'x', reference: 'o-1'),
    submit: submit,
  );

  test('sheet errors are read out to screen readers', () {
    final model = sheet('CAPITEC_PAY', {}, submit: (_) => throw http.ClientException('offline'));
    final said = <String>[];
    var started = 0;
    model
      ..announce = said.add
      ..onPaymentStarted = (() => started++)
      ..pay();
    expect(said, ['Account number: Required\nLast name: Required']);
    expect(started, 0); // nothing went to SYNQT
  });

  test('payment started when the details go to SYNQT, and an offline failure says so', () async {
    const all = {'emailAddress': 'test@example.com', 'customerName.firstName': 'Jane', 'customerName.lastName': 'Doe'};
    final model = sheet('ZAPPER_QR', all, submit: (_) async => throw http.ClientException('offline'));
    var started = 0;
    model
      ..onPaymentStarted = (() => started++)
      ..start(); // everything mandatory is prefilled, so it pays straight away
    expect(started, 1);
    expect(model.processing, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(model.processing, isFalse);
    expect(model.banner, 'Could not reach SYNQT. Check the connection and try again.');
  });

  test('a refused prefilled value comes back into view under its field', () async {
    const all = {'emailAddress': 'test@example.com', 'customerName.firstName': 'Jane', 'customerName.lastName': 'Doe'};
    final model = sheet(
      'ZAPPER_QR',
      all,
      submit: (_) async => throw const SynqtApiException(406, [
        SynqtErrorReason(code: 'INVALID_EMAIL', field: 'emailAddress', description: 'Bad email'),
      ]),
    );
    expect(model.visible('emailAddress'), isFalse);
    model.start();
    await Future<void>.delayed(Duration.zero);
    expect(model.visible('emailAddress'), isTrue);
    expect(model.marks['emailAddress'], 'Check this field (INVALID_EMAIL)');
    expect(model.focusRequest?.path, 'emailAddress');
  });

  test('a prefill that fails its checks is shown with its error from the start', () {
    final model = sheet('ZAPPER_QR', {
      'emailAddress': 'not-an-email',
      'customerName.firstName': 'Jane',
      'customerName.lastName': 'Doe',
    }, submit: (_) async => throw StateError('not sent'));
    expect(model.visible('emailAddress'), isTrue);
    expect(model.marks['emailAddress'], isNotNull);
    expect(model.visible('customerName.firstName'), isFalse);
    expect(model.marks.keys, ['emailAddress']); // valid and blank fields show nothing yet

    // A dropdown prefill that is none of its options is shown, emptied, with the field's error.
    final fpx = sheet('FPX', {'account.accountType': 'gold'}, submit: (_) async => throw StateError('not sent'));
    expect(fpx.visible('account.accountType'), isTrue);
    expect(fpx.values['account.accountType'], '');
    expect(fpx.marks, {'account.accountType': 'Check this field'});
    expect(
      sheet('FPX', {
        'account.accountType': 'savings',
      }, submit: (_) async => throw StateError('not sent')).visible('account.accountType'),
      isFalse,
    );
  });

  test('a field error found on leaving the field is read out once', () {
    final model = sheet('ZAPPER_QR', {}, submit: (_) async => throw StateError('not sent'));
    final field = model.inputs.firstWhere((input) => input.path == 'emailAddress');
    final said = <String>[];
    model.announce = said.add;
    void leaveWith(String value) => model
      ..focus(field.path, true)
      ..setValue(field, value)
      ..focus(field.path, false);
    leaveWith('nope');
    leaveWith('still-nope'); // the same error again is not repeated
    expect(said, ['Email address: ${model.marks['emailAddress']}']);
    leaveWith('test@example.com');
    expect(said, hasLength(1));
  });

  test('closing after SYNQT accepted the payment returns that result', () async {
    const all = {'emailAddress': 'test@example.com', 'customerName.firstName': 'Jane', 'customerName.lastName': 'Doe'};
    final accepted = parseCreatePayin(
      '{"paymentMethodResponse":{"paymentMethodCode":"ZAPPER_QR","qrCode":"https://example.com/qr.png"}}',
    );
    final model = sheet('ZAPPER_QR', all, submit: (_) async => accepted);
    final results = <CreatePayinResult?>[];
    model
      ..onFinish = results.add
      ..start();
    await Future<void>.delayed(Duration.zero);
    expect(model.next?.qrCodeImageUrl, 'https://example.com/qr.png');
    model
      ..close()
      ..close();
    expect(results, [accepted]); // once
  });

  test('orbit dots follow the Lottie keyframes', () {
    expect(ease(0), closeTo(0, 0.001));
    expect(ease(0.5), closeTo(0.5, 0.001));
    expect(ease(1), closeTo(1, 0.001));
    expect(orbitDot(0).$1, closeTo(0, 0.001)); // magenta starts at the top
    expect(orbitDot(0).$2, closeTo(40, 0.001));
    expect(orbitDot(96.05).$1, closeTo(360, 0.01)); // one full turn
    expect(orbitDot(130).$2, closeTo(0, 0.001)); // resting in the hub
    expect(orbitDot(174).$2, closeTo(40, 0.001)); // back out, ready to loop
    // Aqua runs 7.2 frames behind; the file starts it at -35.51 on the y axis.
    expect(orbitDot(-orbitDelay).$2, closeTo(35.51, 0.05));
  });

  test('return url matches its path only', () {
    final back = Uri.parse('https://x.io/return');
    expect(isReturn(Uri.parse('https://x.io/return?idPayin=1'), back), isTrue);
    expect(isReturn(Uri.parse('https://x.io/returned'), back), isFalse);
    expect(isReturn(Uri.parse('https://evil.io/return'), back), isFalse);
  });

  test('intent links become the app link they stand for', () {
    expect(
      intentUrl('intent://pay?pa=m@bank&am=10#Intent;scheme=upi;package=com.bank;end').toString(),
      'upi://pay?pa=m@bank&am=10',
    );
    expect(intentUrl('intent://pay#Intent;package=com.bank;end'), isNull); // no scheme
    expect(intentUrl('intent://x#Intent;scheme=javascript;end'), isNull);
    expect(intentUrl('intent://x#Intent;scheme=https;end'), isNull);
    expect(intentUrl('upi://pay'), isNull);
  });

  group('over HTTP', () {
    group('the sheet\'s bank list', () {
      // Answers each request with the next status (the last repeats) and counts the requests.
      Future<(List<PaymentOperator>?, int)> load(List<int> statuses) async {
        var requests = 0;
        final client = MockClient((request) async {
          final status = statuses[requests < statuses.length ? requests : statuses.length - 1];
          requests++;
          return http.Response(
            status == 200
                ? '{"data":[{"paymentMethodCode":"OFFLINE","paymentOperators":[{"code":"ABSA","name":"Absa"}]}]}'
                : '{"errors":[]}',
            status,
          );
        });
        final form = methodForms.firstWhere((form) => form.code == 'OFFLINE');
        final loaded = await payin('order-1', client).sheetOperators(form, retryAfter: Duration.zero);
        return (loaded, requests);
      }

      test('server errors are retried twice, then the list loads', () async {
        final (loaded, requests) = await load([503, 500, 200]);
        expect(loaded?.map((paymentOperator) => paymentOperator.code), ['ABSA']);
        expect(requests, 3);
      });

      test('three failures mean the list could not be loaded', () async {
        final (loaded, requests) = await load([503]);
        expect(loaded, isNull);
        expect(requests, 3);
      });

      test('a refusal is not retried', () async {
        final (loaded, requests) = await load([403]);
        expect(loaded, isNull);
        expect(requests, 1);
      });

      test('a connection failure is retried', () async {
        var requests = 0;
        final client = MockClient(
          (_) async => ++requests < 3 ? throw http.ClientException('offline') : http.Response('{"data":[]}', 200),
        );
        final form = methodForms.firstWhere((form) => form.code == 'OFFLINE');
        expect(await payin('order-1', client).sheetOperators(form, retryAfter: Duration.zero), isEmpty);
        expect(requests, 3);
      });
    });
  });

  test('time left counts down to the expiry', () {
    final now = DateTime.parse('2026-10-27T13:16:32Z');
    expect(timeLeft('2026-10-27T15:15:49.725253752Z', now), '01:59:17');
    expect(timeLeft('2026-10-27T13:00:00Z', now), '');
    expect(timeLeft('not a time', now), isNull);
  });

  test('a retry must be the same method as the existing payin', () {
    const existing = '{"paymentMethodResponse":{"paymentMethodCode":"CAPITEC_PAY"}}';
    requireSameMethod(existing, 'CAPITEC_PAY'); // a real retry passes
    requireSameMethod(
      '{"redirectTo":{"method":"GET","url":"https://example.com"}}',
      'FNB_DIRECT_EFT',
    ); // nothing to compare
    try {
      requireSameMethod(existing, 'FNB_DIRECT_EFT');
      fail('expected a 409');
    } on SynqtApiException catch (error) {
      expect(error.httpCode, 409);
      expect(
        error.errors[0].description,
        'This payin was already started with CAPITEC_PAY. Start a new payin to pay another way.',
      );
      expect(payinErrors(error).map((payinError) => payinError.text), [
        'This payment was already started with another payment method. Start a new payment to pay another way.',
      ]);
    }
  });

  test('app links fall back to the app\'s own scheme', () {
    expect(appLinks('https://pos.snapscan.io/qr/abc?id=1', 'snapscan'), [
      'https://pos.snapscan.io/qr/abc?id=1',
      'snapscan://pos.snapscan.io/qr/abc?id=1',
    ]);
    expect(appLinks('https://www.zapper.com/payWithZapper?qr=1', null), ['https://www.zapper.com/payWithZapper?qr=1']);
  });

  test('failure reasons have a payer message', () {
    expect(
      const FailureReason(code: 'PAYMENT_PROCESS_ERROR').payerMessage,
      startsWith('Something went wrong while processing your payment.'),
    );
    expect(
      const FailureReason(code: 'NEW_CODE').payerMessage,
      'Your payment could not be completed. Please try again, or choose another payment method.',
    );
  });
}
