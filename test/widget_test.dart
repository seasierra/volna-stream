import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:volna_stream/backend.dart';
import 'package:volna_stream/main.dart';
import 'package:volna_stream/model.dart';
import 'package:volna_stream/player.dart';
import 'package:volna_stream/ui/details.dart';
import 'package:volna_stream/ui/results.dart';

const link = 'magnet:?xt=urn:btih:0123456789012345678901234567890123456789&dn=Home+video';

Map<String, dynamic> film(int id, String title, {int votes = 120}) => <String, dynamic>{
      'kind': 'movie', 'id': id, 'title': title, 'original': null, 'date': '2024-03-01',
      'rating': 7.25, 'votes': votes, 'genres': <dynamic>['Drama'], 'poster': null,
    };

class FakeBackend implements Backend {
  final calls = <String>[];
  final sent = <String, Map<String, Object?>>{};
  var torrentState = 'live';
  var present = false;
  /// Bytes of the files selected for download.
  var wanted = 0;
  var keyed = true;
  Object? saved = {
    'recent': ['earlier'],
    'sections': [
      {'id': 'tv:18', 'name': 'Drama', 'sub': true},
    ],
  };

  Map<String, dynamic> _torrent() => <String, dynamic>{
        'torrent': 4,
        'hash': 'abc',
        'files': [
          <String, dynamic>{'index': 1, 'name': 'part 1.mp4', 'size': 100},
          <String, dynamic>{'index': 2, 'name': 'part 2.mp4', 'size': 200},
        ],
      };

  @override
  Future<dynamic> call(String command, [Map<String, Object?> args = const {}]) async {
    calls.add(command);
    sent[command] = args;
    switch (command) {
      case 'has_key':
        return keyed;
      case 'save_key':
        if (args['key'] != 'good') throw BackendError('TMDB refused the API key.');
        keyed = true;
        return null;
      case 'add_magnet':
        present = true;
        wanted = 0;
        return _torrent();
      case 'files':
        return _torrent();
      case 'download':
        wanted = 300;
        torrentState = 'live';
        return null;
      case 'set_paused':
        torrentState = 'paused';
        return null;
      case 'remove':
        present = false;
        return null;
      case 'lookup':
        return present ? 4 : null;
      case 'progress':
        if (!present) throw BackendError('unknown torrent');
        return <String, dynamic>{'done': 0, 'total': wanted, 'state': torrentState, 'error': null, 'down_speed': 0, 'peers': 0, 'found': 0};
      case 'load_settings':
        return saved;
      case 'save_settings':
        saved = args['settings'];
        return null;
      case 'search':
        return <String, dynamic>{
          'next': null,
          // Listed twice, as overlapping pages can.
          'items': [film(1, 'Sample film'), film(2, 'Unrated film', votes: 0), film(1, 'Sample film')],
        };
      case 'title':
        return <String, dynamic>{
          'item': film(args['id']! as int, 'Sample film'),
          'tagline': '', 'overview': 'What it is about.', 'runtime': 125, 'seasons': <dynamic>[], 'episodes': 0,
          'makers': <dynamic>['Someone'], 'cast': <dynamic>[], 'backdrop': null, 'shots': <dynamic>[],
        };
      case 'downloads':
        return <String, dynamic>{
          'folder': 'C:\\Sample',
          'items': [
            <String, dynamic>{'torrent': 0, 'name': 'Sample download', 'state': 'paused', 'error': null, 'done': 5, 'total': 10, 'uploaded': 0, 'down_speed': 0, 'up_speed': 0},
          ],
        };
      default:
        throw BackendError('unexpected $command');
    }
  }
}

void main() {
  test('says what a download is waiting for', () {
    Transfer transfer(Map<String, dynamic> changes) => Transfer(0, <String, dynamic>{
          'done': 0, 'total': 2097152, 'state': 'live', 'error': null, 'down_speed': 0, 'peers': 0, 'found': 0, ...changes,
        });
    expect(transfer({}).line, 'Looking for peers');
    expect(transfer({'found': 7}).supply, 'Connecting to peers (7 found)');
    expect(transfer({'done': 1048576, 'peers': 3, 'found': 7, 'down_speed': 524288}).line, 'Downloaded 1.0 MB of 2.0 MB · 3 of 7 peers · 512.0 KB/s');
    expect(transfer({'state': 'paused'}).supply, 'Download paused');
    expect(transfer({'done': 2097152}).line, 'Downloaded 2.0 MB of 2.0 MB');
    expect(transfer({'total': 0}).line, '');
  });

  test('describes a title', () {
    final item = Item(film(1, 'Sample film'));
    expect((item.key, item.score), ('movie:1', '★ 7.3'));
    expect(item.headline, ['Movie', '2024']);
    expect(Item(film(2, 'New', votes: 0)).score, 'Not rated');
    expect(formatDate(item.date), '01.03.2024');
    expect(formatDate(''), '');
    expect(Section({'id': 'tv:18', 'name': 'Drama', 'sub': true}).label, 'Drama · Series');
    expect(Section({'id': 'movie', 'name': 'Movies', 'sub': false}).label, 'Movies');
    expect(magnetName(link), 'Home video');
    expect(magnetName('magnet:?xt=urn:btih:ab'), 'Unnamed torrent');
  });

  test('asks for a key before searching', () async {
    final backend = FakeBackend()..keyed = false;
    final model = AppModel(backend: backend, player: PlayerModel());
    await model.start();
    expect(model.status, contains('TMDB API key'));
    expect(backend.calls, isNot(contains('search')));
    await expectLater(model.saveKey('bad'), throwsA(isA<BackendError>()));
    expect(model.hasKey, false);
    await model.saveKey('good');
    await Future<void>.delayed(Duration.zero);
    expect((model.hasKey, model.results.length), (true, 2));
    model.dispose();
  });

  testWidgets('searches, gives a title a magnet link and opens downloads', (tester) async {
    // Tall enough for the whole panel to be built.
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend();
    final model = AppModel(backend: backend, player: PlayerModel());
    await tester.pumpWidget(VolnaStream(model));
    await model.start();
    await tester.pumpAndSettle();
    expect(find.text('Sample film'), findsOneWidget);
    expect(find.text('2 titles'), findsOneWidget);
    expect(find.text('Drama · Series'), findsOneWidget);
    expect(find.text('earlier'), findsOneWidget);
    expect(find.byType(NoDetails), findsOneWidget, reason: 'the panel keeps its place');
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField).first, 'fresh');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect((backend.saved! as Map)['recent'], ['fresh', 'earlier']);

    await tester.ensureVisible(find.text('Sample film'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample film'));
    await tester.pumpAndSettle();

    Finder inPanel(Finder what) => find.descendant(of: find.byType(Details), matching: what);
    Future<void> press(Finder what) async {
      await tester.ensureVisible(what);
      await tester.pumpAndSettle();
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    expect(inPanel(find.text('What it is about.')), findsOneWidget);
    expect(inPanel(find.textContaining('2h 5m')), findsOneWidget);
    expect(find.byTooltip('Watch'), findsNothing, reason: 'nothing to watch without a magnet link');
    expect((model.canStart, model.canPause, model.canStop), (false, false, false));

    // Starred, it is listed under Watch later and remembered.
    await press(inPanel(find.text('Watch later')));
    expect(((backend.saved! as Map)['later'] as List).single['id'], 1);
    expect(inPanel(find.text('Saved')), findsOneWidget);
    await press(find.byTooltip('Watch later'));
    expect(find.text('Unrated film'), findsNothing);
    await press(find.descendant(of: find.byType(TitleCard), matching: find.text('Saved')));
    expect((backend.saved! as Map)['later'], isEmpty);
    expect(find.textContaining('Nothing saved yet'), findsOneWidget);
    await press(find.byTooltip('Watch later'));

    final box = inPanel(find.byType(TextField));
    await tester.ensureVisible(box);
    await tester.enterText(box, 'https://example.test/file.torrent');
    await press(inPanel(find.text('Add magnet')));
    expect(inPanel(find.text('That is not a magnet link.')), findsOneWidget);
    expect(backend.calls, isNot(contains('add_magnet')));

    await tester.enterText(box, link);
    await press(inPanel(find.text('Add magnet')));
    expect(backend.sent['add_magnet'], {'magnet': link});
    expect(inPanel(find.text('Home video')), findsOneWidget);
    expect(find.byTooltip('Watch', skipOffstage: false), findsOneWidget);
    expect((backend.saved! as Map)['magnets'], {'movie:1': link});
    expect((backend.saved! as Map)['torrents'], {'movie:1': 'abc'});
    expect(backend.calls, isNot(contains('download')), reason: 'nothing downloads until asked');

    await press(find.text('Start'));
    expect(backend.sent['download'], {'torrent': 4, 'files': [1, 2]});
    expect((model.canStart, model.canPause, model.canStop), (false, true, true));

    await press(find.text('Pause'));
    expect(backend.sent['set_paused'], {'torrent': 4, 'paused': true});
    expect(model.playbackLine, contains('Download paused'));
    expect((model.canStart, model.canPause), (true, false));

    // Selected again later, the torrent is found without adding the link again.
    backend.calls.clear();
    model.closeDetails();
    await tester.pumpAndSettle();
    await press(find.text('Sample film'));
    expect(model.torrent, 4);
    expect(backend.calls, isNot(contains('add_magnet')));

    await tester.ensureVisible(find.text('Stop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(backend.calls, isNot(contains('remove')), reason: 'deleting takes a second press');
    await tester.tap(find.text('Delete?'));
    await tester.pumpAndSettle();
    expect(backend.sent['remove'], {'torrent': 4, 'deleteFiles': true});
    expect((model.torrent, model.canStop, model.playbackLine), (null, false, ''));

    // The link stays, so Start brings the torrent back.
    await press(find.text('Start'));
    expect(backend.sent['add_magnet'], {'magnet': link});
    await press(inPanel(find.text('Remove magnet')));
    expect((model.magnet, model.canStart), (null, false));
    expect((backend.saved! as Map)['magnets'], isEmpty);
    backend.calls.clear();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Downloads'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Sample download'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, link);
    await tester.tap(find.text('Add magnet'));
    await tester.pump();
    await tester.pump();
    expect(backend.sent['add_magnet'], {'magnet': link});
    await tester.tap(find.text('Delete files'));
    await tester.pump();
    expect(find.text('Confirm: delete for good'), findsOneWidget);
    expect(backend.calls, isNot(contains('remove')));

    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });
}
