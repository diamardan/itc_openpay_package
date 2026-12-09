/// Resultado tipado de una tokenización exitosa.
///
/// [sourceId] es el identificador (`tok_...`) que debes enviar a tu propio
/// backend para procesar el cargo con tu llave privada. Es un valor
/// sensible: no lo registres en logs rutinarios ni lo expongas en la UI.
class TokenizeCardResult {
  /// Identificador del token devuelto por OpenPay. Nunca vacío.
  final String sourceId;

  /// Marca de la tarjeta (p. ej. `visa`), cuando OpenPay la reporta.
  final String? brand;

  /// Últimos 4 dígitos de la tarjeta tokenizada, cuando se reportan.
  final String? last4;

  /// Fecha de creación del token, cuando OpenPay la reporta.
  final DateTime? creationDate;

  /// Crea el resultado validando que exista [sourceId].
  TokenizeCardResult({
    required this.sourceId,
    this.brand,
    this.last4,
    this.creationDate,
  }) {
    if (sourceId.trim().isEmpty) {
      throw ArgumentError.value(
        sourceId,
        'sourceId',
        'La respuesta de tokenización no incluyó un identificador',
      );
    }
  }

  /// Resumen seguro: nunca contiene PAN, CVV ni el `sourceId` completo.
  @override
  String toString() {
    final tail = sourceId.length >= 4
        ? sourceId.substring(sourceId.length - 4)
        : '';
    return 'TokenizeCardResult(sourceId: ••••$tail, brand: $brand, last4: $last4)';
  }
}
