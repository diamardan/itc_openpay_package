import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../constants/openpay_constants.dart';
import '../models/card_model.dart';
import 'token_only_config.dart';
import 'token_only_exception.dart';
import 'tokenize_result.dart';

/// Servicio de tokenización Token-Only de OpenPay.
///
/// Únicamente tokeniza tarjetas contra el endpoint `/tokens` autenticando
/// con la **llave pública** (HTTP Basic, usuario = publicKey, contraseña
/// vacía). No realiza cargos, no usa `privateKey` y no depende de
/// `OpenPayConfig` ni de los providers/controladores Legacy.
///
/// El cliente HTTP puede inyectarse para pruebas. Responsabilidad de cierre:
/// si el servicio creó su propio cliente, [close] lo cierra; si el cliente
/// fue inyectado, cerrar sigue siendo responsabilidad de quien lo inyectó.
class OpenPayTokenOnlyService {
  /// Configuración Token-Only (merchantId, publicKey, isSandbox).
  final TokenOnlyConfig config;

  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;

  /// Crea el servicio. Parámetros pensados para pruebas:
  /// un `http.Client` falso (p. ej. `MockClient`) y un [timeout] corto.
  OpenPayTokenOnlyService(
    this.config, {
    http.Client? client,
    Duration? timeout,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _timeout = timeout ?? const Duration(seconds: OpenPayConstants.timeoutSeconds);

  String get _baseUrl => config.isSandbox
      ? OpenPayConstants.sandboxBaseUrl
      : OpenPayConstants.productionBaseUrl;

  /// Tokeniza [card] y devuelve el resultado tipado con el `sourceId`.
  ///
  /// No persiste ni registra el PAN o CVV. Envía solo los campos que exige
  /// el endpoint de tokenización, con la expiración normalizada por
  /// `CardModel.toJson()` y sin la dirección (no necesaria aquí).
  ///
  /// [deviceSessionId]: identificador antifraude **externo y oficial**
  /// (generado por la herramienta antifraude de OpenPay, p. ej. Openpay.js).
  /// Es opcional en la creación de tokens: si no se proporciona, el campo
  /// se omite del payload. Este servicio **nunca** genera un UUID local
  /// como sustituto, porque no equivale a la huella oficial del dispositivo.
  /// La integración antifraude oficial queda pendiente antes de producción.
  ///
  /// Lanza [TokenOnlyException] ante cualquier fallo (validación,
  /// comunicación, HTTP o respuesta inválida), sin datos sensibles.
  Future<TokenizeCardResult> tokenizeCard({
    required CardModel card,
    String? deviceSessionId,
  }) async {
    if (!card.isValid) {
      throw TokenOnlyException.validation(
        'Los datos de la tarjeta no son válidos.',
      );
    }

    final payload = <String, dynamic>{...card.toJson()}..remove('address');
    final providedSessionId = deviceSessionId?.trim();
    if (providedSessionId != null && providedSessionId.isNotEmpty) {
      payload['device_session_id'] = providedSessionId;
    }

    final url = Uri.parse(
      '$_baseUrl/${config.merchantId}${OpenPayConstants.tokensEndpoint}',
    );
    final headers = <String, String>{
      'Content-Type': OpenPayConstants.contentTypeJson,
      'User-Agent': OpenPayConstants.userAgentHeader,
      // HTTP Basic: usuario = llave pública, contraseña vacía.
      'Authorization':
          'Basic ${base64Encode(utf8.encode('${config.publicKey}:'))}',
    };

    final http.Response response;
    try {
      response = await _client
          .post(url, headers: headers, body: jsonEncode(payload))
          .timeout(_timeout);
    } on TimeoutException {
      throw TokenOnlyException.communication(
        'La solicitud de tokenización excedió el tiempo de espera.',
      );
    } on SocketException {
      throw TokenOnlyException.communication(
        'Sin conexión con el servicio de tokenización.',
      );
    } on http.ClientException {
      throw TokenOnlyException.communication(
        'No se pudo completar la solicitud de tokenización.',
      );
    }

    if (response.statusCode == 200 || response.statusCode == 201) {
      return _parseSuccess(response.body);
    }
    throw _parseHttpError(response);
  }

  TokenizeCardResult _parseSuccess(String body) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw TokenOnlyException.invalidResponse(
        'La respuesta del servicio no es JSON válido.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw TokenOnlyException.invalidResponse(
        'La respuesta del servicio tiene un formato inesperado.',
      );
    }

    final id = decoded['id'];
    if (id is! String || id.trim().isEmpty) {
      throw TokenOnlyException.invalidResponse(
        'La respuesta no incluyó el identificador del token.',
      );
    }

    final cardJson = decoded['card'] is Map<String, dynamic>
        ? decoded['card'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final brand = cardJson['brand'];
    // La documentación devuelve `card_number` enmascarado (sin `last4`);
    // los últimos 4 dígitos visibles de ahí son los mismos datos públicos.
    String? last4;
    final rawLast4 = cardJson['last4'] ?? cardJson['lastFour'];
    if (rawLast4 is String && rawLast4.isNotEmpty) {
      last4 = rawLast4;
    } else {
      final masked = cardJson['card_number'];
      if (masked is String) {
        final digits = masked.replaceAll(RegExp(r'\D'), '');
        if (digits.length >= 4) {
          last4 = digits.substring(digits.length - 4);
        }
      }
    }
    // La documentación ubica `creation_date` dentro de `card`; algunas
    // respuestas lo traen también (o solo) a nivel raíz.
    final rawCreationDate =
        decoded['creation_date'] ?? cardJson['creation_date'];
    final creationDate = rawCreationDate != null
        ? DateTime.tryParse(rawCreationDate.toString())
        : null;

    return TokenizeCardResult(
      sourceId: id,
      brand: brand is String && brand.isNotEmpty ? brand : null,
      last4: last4,
      creationDate: creationDate,
    );
  }

  TokenOnlyException _parseHttpError(http.Response response) {
    var message = 'El servicio de tokenización rechazó la solicitud.';
    int? errorCode;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final code = decoded['error_code'];
        if (code is int) errorCode = code;
        final description = decoded['description'] ?? decoded['message'];
        if (description is String && description.isNotEmpty) {
          message = description.length > 200
              ? description.substring(0, 200)
              : description;
        }
      }
    } on FormatException {
      // Se conserva el mensaje genérico; nunca se incluye el cuerpo crudo.
    }
    return TokenOnlyException.http(
      statusCode: response.statusCode,
      message: message,
      errorCode: errorCode,
    );
  }

  /// Cierra el cliente HTTP solo si este servicio lo creó.
  ///
  /// Si el cliente fue inyectado, esta llamada no hace nada: su cierre es
  /// responsabilidad de quien lo inyectó.
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
