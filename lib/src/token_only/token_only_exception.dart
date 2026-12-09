/// Categoría de un error de Token-Only.
enum TokenOnlyErrorKind {
  /// Falta o es inválida la configuración (merchantId/publicKey).
  configuration,

  /// Los datos de la tarjeta no superaron la validación local.
  validation,

  /// Falló la comunicación (sin conexión, timeout, error del cliente HTTP).
  communication,

  /// El servicio respondió con un código HTTP de error.
  http,

  /// La respuesta exitosa no era JSON válido o no traía el identificador.
  invalidResponse,
}

/// Excepción tipada de Token-Only.
///
/// Por construcción solo transporta textos seguros: nunca incluye datos de
/// tarjeta (PAN/CVV), credenciales, encabezados de autorización ni cuerpos
/// completos de respuestas.
class TokenOnlyException implements Exception {
  /// Categoría del error.
  final TokenOnlyErrorKind kind;

  /// Mensaje seguro, apto para mostrarse o registrarse.
  final String message;

  /// Código HTTP de la respuesta, cuando aplica.
  final int? statusCode;

  /// Código de error que reporta OpenPay, cuando aplica.
  final int? errorCode;

  const TokenOnlyException._({
    required this.kind,
    required this.message,
    this.statusCode,
    this.errorCode,
  });

  /// Error de configuración: faltan merchantId o publicKey.
  factory TokenOnlyException.configuration(String message) =>
      TokenOnlyException._(kind: TokenOnlyErrorKind.configuration, message: message);

  /// Error de validación de los datos de la tarjeta.
  factory TokenOnlyException.validation(String message) =>
      TokenOnlyException._(kind: TokenOnlyErrorKind.validation, message: message);

  /// Error de comunicación con el servicio de tokenización.
  factory TokenOnlyException.communication(String message) =>
      TokenOnlyException._(kind: TokenOnlyErrorKind.communication, message: message);

  /// Error HTTP reportado por el servicio.
  factory TokenOnlyException.http({
    required int statusCode,
    required String message,
    int? errorCode,
  }) =>
      TokenOnlyException._(
        kind: TokenOnlyErrorKind.http,
        message: message,
        statusCode: statusCode,
        errorCode: errorCode,
      );

  /// La respuesta no pudo interpretarse o incompleta.
  factory TokenOnlyException.invalidResponse(String message) =>
      TokenOnlyException._(kind: TokenOnlyErrorKind.invalidResponse, message: message);

  @override
  String toString() {
    final buffer = StringBuffer('TokenOnlyException(${kind.name}');
    if (statusCode != null) buffer.write(', statusCode: $statusCode');
    if (errorCode != null) buffer.write(', errorCode: $errorCode');
    buffer.write(': $message)');
    return buffer.toString();
  }
}
