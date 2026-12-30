import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import 'core/l10n/locale_controller.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/digital_twin/presentation/edit_metadata_dialog.dart';
import 'features/realtime_telemetry/presentation/realtime_telemetry_panel.dart';
import 'l10n/app_localizations.dart';
import 'shared/widgets/metadata_edit_launcher.dart';
import 'shared/widgets/realtime_telemetry_launcher.dart';

class KiteApp extends ConsumerWidget {
  const KiteApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);
    return ProviderScope(
      key: ObjectKey(ProviderScope.containerOf(context)),
      overrides: [
        metadataEditLauncherProvider.overrideWithValue(showEditMetadataDialog),
        realtimeTelemetryBuilderProvider.overrideWithValue(
          (context, {required sensorUrn, unit, sensorName, onOpenHistory}) =>
              RealtimeTelemetryPanel(
                key: ValueKey('live-$sensorUrn'),
                sensorUrn: sensorUrn,
                unit: unit,
                sensorName: sensorName,
                onOpenHistory: onOpenHistory,
              ),
        ),
      ],
      child: ShadApp.router(
        onGenerateTitle: (context) => L.of(context).appName,
        themeMode: shadThemeMode(theme.mode),
        theme: theme.data(Brightness.light),
        darkTheme: theme.data(Brightness.dark),
        locale: locale.locale,
        supportedLocales: L.supportedLocales,
        localizationsDelegates: L.localizationsDelegates,
        routerConfig: ref.watch(routerProvider),
      ),
    );
  }
}
