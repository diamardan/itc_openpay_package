import 'token_only_exception.dart';

/// Configuración independiente para Token-Only.
///
/// Solo requiere el identificador del comercio y la llave pública de
/// OpenPay. **No declara ni exige privateKey**: la modalidad Token-Only
/// nunca llama endpoints que la requieran.
///
/// En producción la `publicKey` se entrega con `--dart-define` (es pública
/// por diseño); la llave privada permanece exclusivamente en tu backend.
class TokenOnlyConfig {
  /// Identificador del comercio en OpenPay.
  final String merchantId;

  /// Llave pública de OpenPay (publishable key).
  final String publicKey;

  /// `true` usa el entorno sandbox; `false` usa producción.
  final bool isSandbox;

  /// Crea la configuración validando los valores obligatorios.
  ///
  /// Lanza [ArgumentError] si [merchantId] o [publicKey] están vacíos.
  /// Los mensajes nunca incluyen los valores recibidos.
  TokenOnlyConfig({
    required this.merchantId,
    required this.publicKey,
    this.isSandbox = true,
  }) {
    if (merchantId.trim().isEmpty) {
      throw ArgumentError.value(
        merchantId,
        'merchantId',
        'El identificador del comercio es requerido',
      );
    }
    if (publicKey.trim().isEmpty) {
      throw ArgumentError.value(
        publicKey,
        'publicKey',
        'La llave pública es requerida',
      );
    }
  }

  /// Construye la configuración desde `--dart-define`.
  ///
  /// Variables utilizadas (misma convención que el resto del paquete):
  /// `OPENPAY_MERCHANT_ID`, `OPENPAY_PUBLIC_KEY` y `OPENPAY_IS_SANDBOX`
  /// (`true`/`false`, por defecto `true`).
  ///
  /// Lanza [TokenOnlyException] de tipo `configuration` si falta alguna
  /// variable obligatoria, sin exponer valores en el mensaje.
  factory TokenOnlyConfig.fromEnvironment() {
    const merchantId = String.fromEnvironment('OPENPAY_MERCHANT_ID');
    const publicKey = String.fromEnvironment('OPENPAY_PUBLIC_KEY');
    const isSandbox = bool.fromEnvironment(
      'OPENPAY_IS_SANDBOX',
      defaultValue: true,
    );

    if (merchantId.isEmpty || publicKey.isEmpty) {
      throw TokenOnlyException.configuration(
        'Token-Only requiere OPENPAY_MERCHANT_ID y OPENPAY_PUBLIC_KEY '
        'definidas con --dart-define.',
      );
    }

    return TokenOnlyConfig(
      merchantId: merchantId,
      publicKey: publicKey,
      isSandbox: isSandbox,
    );
  }

  @override
  String toString() {
    final tail = merchantId.length >= 4
        ? merchantId.substring(merchantId.length - 4)
        : '';
    return 'TokenOnlyConfig(merchantId: ••••$tail, isSandbox: $isSandbox)';
  }
}
