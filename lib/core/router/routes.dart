import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';

/// Route paths in one place so the router, the sidebar and every `context.go`
/// call agree. Typed constants rather than string literals scattered around.
abstract final class R {
  static const signIn = '/sign-in';
  static const dashboard = '/';
  static const gateways = '/gateways';
  static const digitalTwins = '/digital-twins';

  /// Input is a raw authoritative URN, never a pre-encoded path component.
  /// GoRouter decodes the path parameter once; detail retains this raw identity.
  static String twinDetail(String urn) =>
      '$digitalTwins/${Uri.encodeComponent(urn)}';
  static String gatewayTwin(String gatewayId) =>
      twinDetail('urn:ngsi-ld:Gateway:$gatewayId');
  static String sensorTwin(String gatewayId, String sensorId) =>
      twinDetail('urn:ngsi-ld:Sensor:$gatewayId:$sensorId');
  static const gatewayProvision = '/gateways/provision';
  static const gatewayDetailPattern = '/gateways/:gatewayId';
  static String gatewayDetail(String gatewayId) => '/gateways/$gatewayId';
  static const gatewayVideosPattern = '/gateways/:gatewayId/videos';
  static String gatewayVideos(String gatewayId) =>
      '/gateways/$gatewayId/videos';
  static const adminUsers = '/admin/users';
  static const account = '/account';
  static const license = '/license';
  static const serverError = '/500';

  static bool isAuthRoute(String location) => location.startsWith(signIn);
}

@immutable
class NavItem {
  const NavItem(
    this.label,
    this.path,
    this.icon, {
    this.inSidebar = true,
    this.adminOnly = false,
  });

  /// English/Vietnamese label. Also the fallback if a translation is missing.
  final String label;
  final String path;
  final IconData icon;

  /// Whether the sidebar lists this item.
  final bool inSidebar;

  /// Whether this item is visible only to confirmed Platform Admins.
  final bool adminOnly;

  /// Localised label.
  String labelOf(L l) => switch (path) {
    R.dashboard => l.navDashboard,
    R.gateways => l.navGateways,
    R.digitalTwins => l.navDigitalTwins,
    R.adminUsers => l.navAdminUsers,
    _ => label,
  };
}

@immutable
class NavGroup {
  const NavGroup(this.label, this.items);
  final String label;
  final List<NavItem> items;

  String labelOf(L l) => switch (label) {
    'Overview' => l.navOverview,
    _ => label,
  };
}

const kNavGroups = <NavGroup>[
  NavGroup('Overview', [
    //NavItem('Bảng điều khiển', R.dashboard, Icons.dashboard_outlined),
    NavItem('Quản lý Gateway', R.gateways, Icons.router_outlined),
    NavItem('Digital Twins', R.digitalTwins, Icons.hub_outlined),
    NavItem(
      'Quản lý Người dùng',
      R.adminUsers,
      Icons.people_outline,
      adminOnly: true,
    ),
    NavItem('Giấy phép', R.license, Icons.description_outlined),
  ]),
];

/// Flattened, for resolving the page title and responsive mobile bar.
final kNav = [for (final g in kNavGroups) ...g.items];
