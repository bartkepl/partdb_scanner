import 'dart:math';

/// Generates random unique 7-digit IPNs (1000000–9999999).
class IpnGenerator {
  static const _maxAttempts = 1000;

  /// Returns partId → new IPN, unique against [existing] and each other.
  /// Throws [StateError] if no free number is found (practically only when
  /// the number space is nearly exhausted) instead of returning a duplicate.
  static Map<int, String> generate(Iterable<int> partIds, Set<String> existing, {Random? random}) {
    final rng = random ?? Random.secure();
    final used = <String>{...existing};
    final result = <int, String>{};
    for (final id in partIds) {
      String? ipn;
      for (var i = 0; i < _maxAttempts; i++) {
        final candidate = (rng.nextInt(9000000) + 1000000).toString();
        if (!used.contains(candidate)) {
          ipn = candidate;
          break;
        }
      }
      if (ipn == null) throw StateError('No free IPN found after $_maxAttempts attempts');
      used.add(ipn);
      result[id] = ipn;
    }
    return result;
  }
}
