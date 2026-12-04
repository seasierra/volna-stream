import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import 'backend.dart';
import 'model.dart';
import 'player.dart';
import 'theme.dart';
import 'ui/shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  try {
    runApp(VolnaStream(_model()));
  } catch (error) {
    runApp(MaterialApp(theme: appTheme(), home: Scaffold(body: Center(child: SelectableText('$error')))));
  }
}

AppModel _model() {
  final local = Platform.environment['LOCALAPPDATA']!;
  final roaming = Platform.environment['APPDATA']!;
  // Its own folders, apart from the earlier apps, so none of them share a torrent session.
  final data = p.join(local, 'dev.volnastream');
  Directory(data).createSync(recursive: true);
  final backend = CoreBackend.start(dataDir: data, settingsPath: p.join(roaming, 'dev.volnastream', 'settings.json'));
  final model = AppModel(
    backend: backend,
    player: PlayerModel(logPath: p.join(data, 'player.log')),
    // The system's language, where the database has it; it answers in English otherwise.
    language: WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag(),
  );
  unawaited(model.start());
  return model;
}

class VolnaStream extends StatelessWidget {
  const VolnaStream(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) =>
      MaterialApp(
        title: 'VolnaStream',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        // The lists scroll without bars beside them.
        scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
        home: Shell(model),
      );
}
