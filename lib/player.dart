/// One video at a time, played by media_kit (libmpv) inside the app window.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// What was started: the title it belongs to and the file in its torrent.
class NowPlaying {
  const NowPlaying({required this.key, required this.torrent, required this.file, required this.title});

  /// The title's key, or null when started from Downloads.
  final String? key;
  final int torrent;
  final int file;
  final String title;
}

class PlayerModel extends ChangeNotifier {
  PlayerModel({this.logPath});

  /// The latest playback's log, for finding out why a video did not play.
  final String? logPath;

  Player? _player;
  VideoController? video;
  NowPlaying? now;
  bool playing = false;
  bool buffering = false;
  String? error;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  IOSink? _log;

  /// Created on first use, so nothing native loads until a video is started.
  Future<Player> _ensure() async {
    final existing = _player;
    if (existing != null) return existing;
    final player = _player = Player(configuration: const PlayerConfiguration(title: 'VolnaStream', logLevel: MPVLogLevel.warn));
    video = VideoController(player);
    final platform = player.platform;
    if (platform is NativePlayer) {
      // Slow torrents can leave the player waiting for a long time.
      await platform.setProperty('network-timeout', '300');
    }
    _subscriptions.addAll([
      player.stream.playing.listen((value) => _change(() => playing = value)),
      player.stream.buffering.listen((value) => _change(() => buffering = value)),
      player.stream.completed.listen((done) {
        if (done) stop();
      }),
      player.stream.error.listen((message) {
        _write('error: $message');
        _change(() => error = 'The player reported: ${_hide(message)}');
      }),
      player.stream.log.listen((entry) => _write('[${entry.level}] ${entry.prefix}: ${entry.text}')),
    ]);
    return player;
  }

  void _change(VoidCallback change) {
    change();
    notifyListeners();
  }

  /// Stream addresses carry a secret, which stays out of logs and messages.
  static String _hide(String text) => text.replaceAll(RegExp(r'http://127\.0\.0\.1:\S+'), '<stream>');

  void _write(String line) => _log?.writeln(_hide(line.trimRight()));

  Future<void> play(NowPlaying item, String url) async {
    final player = await _ensure();
    await _log?.close();
    final path = logPath;
    _log = path == null ? null : File(path).openWrite();
    _write('playing ${item.title}');
    _change(() {
      now = item;
      error = null;
      playing = true;
    });
    await player.open(Media(url));
  }

  Future<void> setPaused(bool paused) async => paused ? await _player?.pause() : await _player?.play();

  Future<void> stop() async {
    _change(() {
      now = null;
      playing = false;
      buffering = false;
    });
    await _player?.stop();
    await _log?.flush();
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player?.dispose();
    _log?.close();
    super.dispose();
  }
}
