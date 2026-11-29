import '../../../core/constants/app_routes.dart';

/// Resolved destination for notification deep links and parameterized routes.
class Phase3DeepLinkTarget {
  final String routeName;
  final Object? arguments;

  const Phase3DeepLinkTarget({
    required this.routeName,
    this.arguments,
  });
}

/// Parses Phase 3 notification payloads (`wishlist_ready:{id}`,
/// `outflow_due:{id}`, `splitwise_settle:{id}`) and query-string URIs.
abstract final class Phase3DeepLinks {
  static Phase3DeepLinkTarget? parse(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('wishlist_ready:')) {
      final id = trimmed.substring('wishlist_ready:'.length).trim();
      return Phase3DeepLinkTarget(
        routeName: AppRoutes.phase3Affordability,
        arguments: id.isEmpty ? null : id,
      );
    }

    if (trimmed.startsWith('outflow_due:')) {
      final id = trimmed.substring('outflow_due:'.length).trim();
      return Phase3DeepLinkTarget(
        routeName: AppRoutes.phase3Forecast,
        arguments: id.isEmpty ? null : id,
      );
    }

    if (trimmed.startsWith('splitwise_settle:')) {
      final id = trimmed.substring('splitwise_settle:'.length).trim();
      return Phase3DeepLinkTarget(
        routeName: AppRoutes.phase3SettleUp,
        arguments: id.isEmpty ? null : id,
      );
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.queryParameters.isEmpty) return null;
    final path = uri.path;

    if (path == AppRoutes.phase3Affordability) {
      final itemId = uri.queryParameters['itemId'];
      return Phase3DeepLinkTarget(
        routeName: AppRoutes.phase3Affordability,
        arguments: (itemId == null || itemId.isEmpty) ? null : itemId,
      );
    }
    if (path == AppRoutes.phase3Forecast) {
      final outflowId = uri.queryParameters['outflowId'];
      return Phase3DeepLinkTarget(
        routeName: AppRoutes.phase3Forecast,
        arguments: (outflowId == null || outflowId.isEmpty) ? null : outflowId,
      );
    }
    if (path == AppRoutes.phase3SettleUp) {
      final counterpartyId = uri.queryParameters['counterpartyId'];
      return Phase3DeepLinkTarget(
        routeName: AppRoutes.phase3SettleUp,
        arguments: (counterpartyId == null || counterpartyId.isEmpty)
            ? null
            : counterpartyId,
      );
    }

    return null;
  }
}
