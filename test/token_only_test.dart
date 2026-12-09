import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:itc_openpay_package/itc_openpay_package.dart';

const _merchantId = 'mch_test_123';
const _publicKey = 'pk_test_publicKEY000';
const _cardNumber = '4111111111111111';
const _cvv = '987';

CardModel _validCard() => CardModel(
      cardNumber: _cardNumber,
      holderName: 'TEST USER',
      expirationMonth: '12',
      expirationYear: (DateTime.now().year + 1).toString(),
      cvv2: _cvv,
    );

TokenOnlyConfig _config({bool isSandbox = true}) => TokenOnlyConfig(
      merchantId: _merchantId,
      publicKey: _publicKey,
      isSandbox: isSandbox,
    );

class _Capture {
  Uri? url;
  Map<String, String> headers = {};
  String body = '';
  int calls = 0;
}

MockClient _client(_Capture capture, Future<http.Response> Function() handler) {
  return MockClient((request) async {
    capture.url = request.url;
    capture.headers = Map.of(request.headers);
    capture.body = request.body;
    capture.calls++;
    return handler();
  });
}

http.Response _success() => http.Response(
      jsonEncode({
        'id': 'tok_test_123456',
        'creation_date': '2026-01-02T03:04:05Z',
        'card': {
          'brand': 'visa',
          'last4': '1111',
          'type': 'credit',
          'holder_name': 'TEST USER',
        },
        'used': false,
      }),
      200,
      headers: const {'content-type': 'application/json'},
    );

void _expectNoLeak(Object error) {
  final text = error.toString();
  for (final sensitive in [_cardNumber, _cvv, _publicKey, 'Authorization']) {
    expect(text, isNot(contains(sensitive)), reason: 'fuga de: $sensitive');
  }
}

TokenOnlyException _asTokenError(Object error) {
  expect(error, isA<TokenOnlyException>());
  return error as TokenOnlyException;
}

void main() {
  group('TokenOnlyConfig', () {
    test('configuración directa sin privateKey', () {
      final config = _config();
      expect(config.merchantId, _merchantId);
      expect(config.publicKey, _publicKey);
      expect(config.isSandbox, isTrue);
      expect(config.toString(), isNot(contains(_publicKey)));
    });

    test('error ante merchantId o publicKey vacíos', () {
      expect(
        () => TokenOnlyConfig(merchantId: '', publicKey: _publicKey),
        throwsArgumentError,
      );
      expect(
        () => TokenOnlyConfig(merchantId: _merchantId, publicKey: '  '),
        throwsArgumentError,
      );
    });

    test('fromEnvironment lee dart-define o falla sin exponer valores', () {
      const merchant = String.fromEnvironment('OPENPAY_MERCHANT_ID');
      const publicKey = String.fromEnvironment('OPENPAY_PUBLIC_KEY');
      if (merchant.isEmpty || publicKey.isEmpty) {
        expect(
          () => TokenOnlyConfig.fromEnvironment(),
          throwsA(
            isA<TokenOnlyException>().having(
              (e) => e.kind,
              'kind',
              TokenOnlyErrorKind.configuration,
            ),
          ),
        );
      } else {
        final config = TokenOnlyConfig.fromEnvironment();
        expect(config.merchantId, merchant);
        expect(config.publicKey, publicKey);
      }
    });
  });

  group('OpenPayTokenOnlyService', () {
    test('endpoint sandbox y header Basic solo con publicKey', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async => _success()),
      );

      await service.tokenizeCard(card: _validCard(), deviceSessionId: 'sess-1');

      expect(capture.url.toString(),
          'https://sandbox-api.openpay.mx/v1/$_merchantId/tokens');
      final expectedAuth =
          'Basic ${base64Encode(utf8.encode('$_publicKey:'))}';
      final authorization = capture.headers.entries
          .firstWhere((e) => e.key.toLowerCase() == 'authorization')
          .value;
      expect(authorization, expectedAuth);
      final decoded = utf8.decode(base64Decode(expectedAuth.split(' ').last));
      expect(decoded, '$_publicKey:'); // sin privateKey ni sufijo secreto
    });

    test('endpoint producción cuando isSandbox es false', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(isSandbox: false),
        client: _client(capture, () async => _success()),
      );

      await service.tokenizeCard(card: _validCard());

      expect(capture.url.toString(),
          'https://api.openpay.mx/v1/$_merchantId/tokens');
    });

    test('payload exacto e inclusión de deviceSessionId proporcionado', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async => _success()),
      );

      await service.tokenizeCard(
        card: _validCard(),
        deviceSessionId: 'sess-provided',
      );

      final payload = jsonDecode(capture.body) as Map<String, dynamic>;
      expect(payload.keys.toSet(), {
        'card_number',
        'holder_name',
        'expiration_month',
        'expiration_year',
        'cvv2',
        'device_session_id',
      });
      expect(payload['card_number'], _cardNumber);
      expect(payload['expiration_month'], '12');
      expect(payload['expiration_year'],
          (DateTime.now().year + 1).toString().substring(2));
      expect(payload['device_session_id'], 'sess-provided');
    });

    test('omite device_session_id cuando no se proporciona (sin UUID local)',
        () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async => _success()),
      );

      await service.tokenizeCard(card: _validCard());

      final payload = jsonDecode(capture.body) as Map<String, dynamic>;
      expect(payload.containsKey('device_session_id'), isFalse);
      expect(payload.keys.toSet(), {
        'card_number',
        'holder_name',
        'expiration_month',
        'expiration_year',
        'cvv2',
      });
    });

    test('conserva exactamente el id con formato de la documentación', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(
          capture,
          () async => http.Response(
            jsonEncode({
              'id': 'k1n0mscnjwhxqia8q7cm',
              'card': {
                'card_number': '411111XXXXXX1111',
                'holder_name': 'Juan Perez Ramirez',
                'expiration_year': '20',
                'expiration_month': '12',
                'creation_date': '2014-05-26T11:02:16-05:00',
                'brand': 'visa',
              },
            }),
            200,
          ),
        ),
      );

      final result = await service.tokenizeCard(card: _validCard());

      expect(result.sourceId, 'k1n0mscnjwhxqia8q7cm');
      expect(result.brand, 'visa');
      expect(result.last4, '1111');
      expect(
        result.creationDate,
        DateTime.parse('2014-05-26T11:02:16-05:00'),
      );
    });

    test('parsea sourceId, brand, last4 y creationDate', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async => _success()),
      );

      final result = await service.tokenizeCard(card: _validCard());

      expect(result.sourceId, 'tok_test_123456');
      expect(result.brand, 'visa');
      expect(result.last4, '1111');
      expect(result.creationDate, DateTime.parse('2026-01-02T03:04:05Z'));
      expect(result.toString(), isNot(contains('tok_test_123456')));
    });

    test('respuesta exitosa sin sourceId es invalidResponse', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async => http.Response('{"card":{}}', 200)),
      );

      await expectLater(
        service.tokenizeCard(card: _validCard()),
        throwsA(
          isA<TokenOnlyException>().having(
            (e) => e.kind,
            'kind',
            TokenOnlyErrorKind.invalidResponse,
          ),
        ),
      );
    });

    test('errores HTTP se tipan sin exponer información sensible', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(
          capture,
          () async => http.Response(
            jsonEncode({
              'error_code': 1001,
              'description': 'Tarjeta declinada',
              'category': 'transaction',
            }),
            402,
          ),
        ),
      );

      await expectLater(
        service.tokenizeCard(card: _validCard()),
        throwsA(
          isA<TokenOnlyException>()
              .having((e) => e.kind, 'kind', TokenOnlyErrorKind.http)
              .having((e) => e.statusCode, 'statusCode', 402)
              .having((e) => e.errorCode, 'errorCode', 1001),
        ),
      );
    });

    test('errores de comunicación no propagan el mensaje original', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(
          capture,
          () async => throw http.ClientException(
            'fallo $_cardNumber $_cvv $_publicKey Authorization',
          ),
        ),
      );

      Object? caught;
      try {
        await service.tokenizeCard(card: _validCard());
      } catch (e) {
        caught = e;
      }
      final error = _asTokenError(caught!);
      expect(error.kind, TokenOnlyErrorKind.communication);
      _expectNoLeak(error);
    });

    test('timeout se tipa como communication', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return _success();
        }),
        timeout: const Duration(milliseconds: 50),
      );

      await expectLater(
        service.tokenizeCard(card: _validCard()),
        throwsA(
          isA<TokenOnlyException>().having(
            (e) => e.kind,
            'kind',
            TokenOnlyErrorKind.communication,
          ),
        ),
      );
    });

    test('JSON inválido en respuesta exitosa es invalidResponse', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async => http.Response('no-es-json', 200)),
      );

      await expectLater(
        service.tokenizeCard(card: _validCard()),
        throwsA(
          isA<TokenOnlyException>().having(
            (e) => e.kind,
            'kind',
            TokenOnlyErrorKind.invalidResponse,
          ),
        ),
      );
    });

    test('tarjeta inválida no llega a la red', () async {
      final capture = _Capture();
      final service = OpenPayTokenOnlyService(
        _config(),
        client: _client(capture, () async => _success()),
      );
      final invalid = CardModel(
        cardNumber: '4111111111111112', // Luhn inválido
        holderName: 'TEST USER',
        expirationMonth: '12',
        expirationYear: (DateTime.now().year + 1).toString(),
        cvv2: _cvv,
      );

      Object? caught;
      try {
        await service.tokenizeCard(card: invalid);
      } catch (e) {
        caught = e;
      }
      expect(capture.calls, 0);
      _expectNoLeak(_asTokenError(caught!));
    });

    test('resultados y excepciones no exponen sourceId completo ni secretos', () {
      expect(
        () => TokenizeCardResult(sourceId: ''),
        throwsArgumentError,
      );
      final result = TokenizeCardResult(sourceId: 'tok_super_secret_9999');
      expect(result.toString(), isNot(contains('tok_super_secret_9999')));
      final error = TokenOnlyException.http(statusCode: 500, message: 'error');
      _expectNoLeak(error);
    });
  });
}
