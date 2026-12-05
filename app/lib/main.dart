import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'infra/app_paths.dart';
import 'infra/desktop_window.dart';
import 'infra/json_store.dart';
import 'services/app_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DesktopWindow.configureInitialWindow();

  final paths = AppPaths.resolve();
  final settingsService = SettingsService(
    store: JsonStore(filePath: paths.settingsFilePath),
  );
  await settingsService.load();

  runApp(PolyglotApp(settingsService: settingsService));
}
