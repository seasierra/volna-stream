/// Everything the interface shows, and what its buttons do.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'backend.dart';
import 'player.dart';

typedef Json = Map<String, dynamic>;

/// A movie or a series, as the database lists it.
class Item {
  Item(Json json)
      : kind = json['kind'] as String,
        id = json['id'] as int,
        title = json['title'] as String,
        original = json['original'] as String?,
        date = json['date'] as String,
        rating = (json['rating'] as num).toDouble(),
        votes = json['votes'] as int,
        genres = (json['genres'] as List).cast<String>(),
        poster = json['poster'] as String?;
  final String kind, title, date;
  final String? original, poster;
  final int id, votes;
  final double rating;
  final List<String> genres;

  /// Movies and series are numbered apart.
  String get key => '$kind:$id';

  String get kindName => kind == 'tv' ? 'Series' : 'Movie';

  /// What heads a title: what it is and when it came out.
  List<String> get headline => [kindName, if (date.length >= 4) date.substring(0, 4)];

  String get score => votes == 0 ? 'Not rated' : '★ ${rating.toStringAsFixed(1)}';

  Json toJson() => {
        'kind': kind, 'id': id, 'title': title, 'original': original, 'date': date,
        'rating': rating, 'votes': votes, 'genres': genres, 'poster': poster,
      };
}

class Season {
  Season(Json json)
      : number = json['number'] as int,
        name = json['name'] as String,
        episodes = json['episodes'] as int,
        date = json['date'] as String;
  final String name, date;
  final int number, episodes;
}

/// What a title's own page adds to its listing.
class Info {
  Info(Json json)
      : item = Item(json['item'] as Json),
        imdb = json['imdb'] as String?,
        tagline = json['tagline'] as String,
        overview = json['overview'] as String,
        runtime = json['runtime'] as int,
        seasons = [for (final s in json['seasons'] as List) Season(s as Json)],
        episodes = json['episodes'] as int,
        makers = (json['makers'] as List).cast<String>(),
        cast = (json['cast'] as List).cast<String>(),
        backdrop = json['backdrop'] as String?,
        shots = (json['shots'] as List).cast<String>();
  final Item item;
  final String tagline, overview;
  final int runtime, episodes;
  final List<Season> seasons;
  final List<String> makers, cast, shots;
  final String? imdb, backdrop;

  /// How long it is: minutes for a movie, seasons and episodes for a series.
  String get length {
    if (item.kind == 'tv') {
      return [
        if (seasons.isNotEmpty) count(seasons.length, 'season'),
        if (episodes > 0) count(episodes, 'episode'),
      ].join(' · ');
    }
    if (runtime == 0) return '';
    return runtime < 60 ? '${runtime}m' : '${runtime ~/ 60}h ${runtime % 60}m';
  }
}

/// One of the torrents there are for a title.
class Offer {
  Offer(Json json)
      : hash = json['hash'] as String,
        title = json['title'] as String,
        filename = json['filename'] as String?,
        file = json['file'] as int?,
        quality = json['quality'] as String,
        seeders = json['seeders'] as int?,
        size = json['size'] as int?,
        magnet = json['magnet'] as String;
  final String hash, title, quality, magnet;
  final String? filename;

  /// The wanted video's place among the torrent's files, and its size.
  final int? file, size;
  final int? seeders;

  String get details => [
        quality,
        if (seeders != null) count(seeders!, 'seeder'),
        if (size != null) formatSize(size!),
      ].where((s) => s.isNotEmpty).join(' · ');
}

class VideoFile {
  VideoFile(Json json)
      : index = json['index'] as int,
        name = json['name'] as String,
        size = json['size'] as int;
  final int index, size;
  final String name;
}

class Files {
  Files(Json json)
      : torrent = json['torrent'] as int,
        hash = json['hash'] as String,
        files = [for (final f in json['files'] as List) VideoFile(f as Json)];
  final int torrent;
  final String hash;
  final List<VideoFile> files;
}

/// How a torrent's download is going.
class Transfer {
  Transfer(this.torrent, Json json)
      : done = json['done'] as int,
        total = json['total'] as int,
        state = json['state'] as String,
        error = json['error'] as String?,
        speed = json['down_speed'] as int,
        peers = json['peers'] as int,
        found = json['found'] as int;
  final int torrent, done, total, speed, peers, found;
  final String state;
  final String? error;

  /// Files are selected and the torrent is running.
  bool get active => total > 0 && (state == 'live' || state == 'initializing');

  bool get _complete => total > 0 && done >= total;

  /// Why data is or is not arriving; empty once everything is here.
  String get supply {
    if (error != null) return 'Download error: $error';
    if (state == 'paused') return 'Download paused';
    if (state == 'initializing') return 'Checking files';
    if (_complete || total == 0) return '';
    if (peers == 0) return found == 0 ? 'Looking for peers' : 'Connecting to peers ($found found)';
    return '$peers of $found peers · ${formatSize(speed)}/s';
  }

  String get line => [if (done > 0) 'Downloaded ${formatSize(done)} of ${formatSize(total)}', supply].where((s) => s.isNotEmpty).join(' · ');
}

/// A genre, or all movies or all series.
class Section {
  Section(Json json)
      : id = json['id'] as String,
        name = json['name'] as String,
        sub = json['sub'] as bool;
  final String id, name;
  final bool sub;

  /// Movies and series share genre names, so a genre says which it is.
  String get label => sub ? '$name · ${id.startsWith('tv') ? 'Series' : 'Movies'}' : name;

  Json toJson() => {'id': id, 'name': name, 'sub': sub};
}

String formatSize(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

/// `2024-03-01` as 01.03.2024.
String formatDate(String date) {
  final parts = date.split('-');
  return parts.length == 3 ? parts.reversed.join('.') : '';
}

String count(int n, String thing) => n == 1 ? '1 $thing' : '$n ${thing}s';

/// The name a magnet link gives its torrent.
String magnetName(String link) {
  final name = Uri.tryParse(link)?.queryParameters['dn'];
  return name == null || name.isEmpty ? 'Unnamed torrent' : name;
}

class AppModel extends ChangeNotifier {
  AppModel({required this.backend, required this.player, this.language = 'en-US'}) {
    player.addListener(notifyListeners);
  }

  static const _recentLimit = 12;
  static const _noKey = 'Add your TMDB API key to search movies and series.';

  final Backend backend;
  final PlayerModel player;

  /// The language titles and descriptions are asked for in.
  final String language;

  /// Whether a database key is saved; null until the core has said.
  bool? hasKey;

  List<String> recent = [];
  List<Section> sections = [];
  List<Section>? tree;

  String query = '';
  Section? section;
  String sort = 'popular';
  List<Item> results = [];
  int? nextPage;
  bool loading = false;
  String status = '';
  int _search = 0;

  Item? selected;
  Info? info;
  Files? files;

  /// The selected title's torrent, if it has one.
  int? torrent;

  /// The magnet link chosen for each title, by its key.
  final _magnets = <String, String>{};

  /// Which torrent each title's magnet became, by info hash.
  final _torrents = <String, String>{};

  /// What each title's magnet was chosen for, by its key: the video's place in the torrent, and
  /// a series' season and episode.
  final _picks = <String, Json>{};

  /// The torrents there are for the selected title, or its chosen episode; null until listed.
  List<Offer>? offers;
  String offersNote = '';
  bool offersFailed = false;
  int? season;
  int episode = 1;
  int _listing = 0;

  String note = '';
  String message = '';
  Transfer? _selectedTransfer;
  Transfer? _playingTransfer;
  bool busy = false;

  bool showDownloads = false;
  bool showLater = false;

  /// Titles starred to watch later, newest first, as they looked when last seen.
  List<Item> later = [];

  Timer? _ticker;

  String get heading => query.isNotEmpty ? 'Results for "$query"' : section?.label ?? 'Movies and series';

  Future<void> start() async {
    await _loadSettings();
    try {
      hasKey = await backend.call('has_key') as bool;
    } catch (error) {
      status = 'The saved key could not be read: $error';
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    if (hasKey == false) {
      status = _noKey;
      notifyListeners();
    } else if (hasKey == true) {
      await search();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    player.removeListener(notifyListeners);
    super.dispose();
  }

  // Settings

  Future<void> _loadSettings() async {
    try {
      final saved = await backend.call('load_settings') as Json?;
      recent = (saved?['recent'] as List? ?? []).cast<String>().toList();
      sections = [for (final s in saved?['sections'] as List? ?? []) Section(s as Json)];
      _magnets.addAll((saved?['magnets'] as Map? ?? {}).cast<String, String>());
      _torrents.addAll((saved?['torrents'] as Map? ?? {}).cast<String, String>());
      _picks.addAll((saved?['picks'] as Map? ?? {}).cast<String, Json>());
      later = [for (final r in saved?['later'] as List? ?? []) Item(r as Json)];
    } catch (error) {
      status = 'Settings could not be read: $error';
    }
    notifyListeners();
  }

  Future<void> _saveSettings() async {
    notifyListeners();
    try {
      await backend.call('save_settings', {
        'settings': {
          'recent': recent,
          'sections': [for (final s in sections) s.toJson()],
          'magnets': _magnets,
          'torrents': _torrents,
          'picks': _picks,
          'later': [for (final r in later) r.toJson()],
        },
      });
    } catch (error) {
      status = 'Settings could not be saved: $error';
      notifyListeners();
    }
  }

  void removeRecent(String text) {
    recent = [...recent]..remove(text);
    _saveSettings();
  }

  void clearRecent() {
    recent = [];
    _saveSettings();
  }

  bool isLater(String key) => later.any((r) => r.key == key);

  void toggleLater(Item item) {
    later = isLater(item.key) ? [for (final r in later) if (r.key != item.key) r] : [item, ...later];
    _saveSettings();
  }

  /// Starred titles take the newer numbers a search brings.
  void _refreshLater(List<Item> found) {
    final fresh = {for (final r in found) r.key: r};
    if (!later.any((r) => fresh.containsKey(r.key))) return;
    later = [for (final r in later) fresh[r.key] ?? r];
    _saveSettings();
  }

  Future<List<Section>> loadTree() async =>
      tree ??= [for (final s in await backend.call('sections', {'language': language}) as List) Section(s as Json)];

  void saveSections(Set<String> chosen) {
    // Kept in the order of the database's list.
    sections = [for (final s in tree ?? <Section>[]) if (chosen.contains(s.id)) s];
    _saveSettings();
    if (section != null && !chosen.contains(section!.id)) chooseSection(null);
  }

  // Database key

  /// Hands the key to the core, which keeps it if the database accepts it. Throws if not.
  Future<void> saveKey(String key) async {
    await backend.call('save_key', {'key': key});
    hasKey = true;
    tree = null;
    notifyListeners();
    unawaited(search());
  }

  // Search

  void runSearch(String text) {
    query = text.trim();
    showDownloads = showLater = false;
    if (query.isNotEmpty) {
      recent = [query, ...recent.where((q) => q.toLowerCase() != query.toLowerCase())].take(_recentLimit).toList();
      _saveSettings();
    }
    search();
  }

  void chooseSection(Section? chosen) {
    section = chosen;
    showDownloads = showLater = false;
    search();
  }

  void chooseSort(String value) {
    sort = value;
    search();
  }

  Future<void> search({bool append = false}) async {
    final request = ++_search;
    if (!append) {
      selected = null;
      results = [];
      nextPage = null;
    }
    if (hasKey == false) {
      loading = false;
      status = _noKey;
      notifyListeners();
      return;
    }
    loading = true;
    status = 'Loading…';
    notifyListeners();
    try {
      final page = await backend.call('search', {
        'query': query,
        'section': section?.id,
        'sort': sort,
        'page': append ? nextPage : null,
        'language': language,
      }) as Json;
      if (request != _search) return;
      // The database's pages can overlap.
      final listed = {for (final r in results) r.key};
      results = [...results, for (final found in page['items'] as List) if (listed.add(Item(found as Json).key)) Item(found)];
      nextPage = page['next'] as int?;
      _refreshLater(results);
      status = results.isEmpty ? 'No titles found.' : '';
    } catch (error) {
      if (request != _search) return;
      status = '$error';
    }
    loading = false;
    notifyListeners();
  }

  // Side panel

  /// The player is on the selected title.
  bool get selectedIsPlaying => selected != null && player.now?.key == selected!.key;

  String get playbackLine {
    var label = '';
    if (selectedIsPlaying) label = player.buffering ? 'Buffering…' : (player.playing ? 'Playing' : 'Paused');
    final problem = selectedIsPlaying ? player.error : null;
    final text = message.isNotEmpty ? message : problem ?? '';
    final transfer = (selectedIsPlaying ? playingTransfer : _selectedTransfer)?.line ?? '';
    return text.isNotEmpty ? text : [label, transfer].where((s) => s.isNotEmpty).join(' · ');
  }

  /// The download behind the video, once known.
  Transfer? get playingTransfer => _playingTransfer?.torrent == player.now?.torrent ? _playingTransfer : null;

  /// What to write over the video while it waits for data.
  String get bufferingLine {
    if (!player.buffering) return '';
    final supply = playingTransfer?.supply ?? '';
    return supply.isEmpty ? 'Buffering…' : 'Buffering… $supply';
  }

  Future<void> select(Item item) async {
    if (selected?.key == item.key) return;
    selected = item;
    info = null;
    files = null;
    torrent = null;
    note = message = '';
    _selectedTransfer = null;
    busy = false;
    _listing++;
    offers = null;
    offersFailed = false;
    offersNote = 'Looking for magnets…';
    season = null;
    episode = 1;
    notifyListeners();
    unawaited(_findTorrent(item));
    if (hasKey == false) {
      note = _noKey;
      offersNote = '';
      notifyListeners();
      return;
    }
    try {
      // Read afresh each time a title is selected.
      final loaded = Info(await backend.call('title', {'kind': item.kind, 'id': item.id, 'language': language}) as Json);
      _refreshLater([loaded.item]);
      if (selected?.key != item.key) return;
      info = loaded;
      _chooseFirstEpisode(loaded);
      unawaited(findOffers());
    } catch (error) {
      if (selected?.key != item.key) return;
      note = 'The description could not be loaded: $error';
      offersNote = 'Magnets cannot be listed without the description.';
    }
    notifyListeners();
  }

  void closeDetails() {
    selected = null;
    notifyListeners();
  }

  /// An earlier run may already have this title's torrent.
  Future<void> _findTorrent(Item item) async {
    final hash = _torrents[item.key];
    if (hash == null) return;
    try {
      final found = await backend.call('lookup', {'hash': hash}) as int?;
      if (found == null || selected?.key != item.key) return;
      torrent = found;
      await tick();
    } catch (_) {
      // Opening the title will find it again.
    }
  }

  // Magnet links

  /// The seasons of the selected series that have episodes.
  List<Season> get seasons => [for (final s in info?.seasons ?? <Season>[]) if (s.episodes > 0) s];

  /// A series opens at the episode last chosen, otherwise at its start; specials come last.
  void _chooseFirstEpisode(Info loaded) {
    if (loaded.item.kind != 'tv' || seasons.isEmpty) return;
    final pick = _picks[loaded.item.key];
    final before = seasons.where((s) => s.number == pick?['season']).firstOrNull;
    final first = before ?? seasons.where((s) => s.number > 0).firstOrNull ?? seasons.first;
    season = first.number;
    final last = pick?['episode'] as int? ?? 1;
    episode = before != null && last <= first.episodes ? last : 1;
  }

  void chooseSeason(int number) {
    season = number;
    episode = 1;
    findOffers();
  }

  void chooseEpisode(int number) {
    episode = number;
    findOffers();
  }

  /// Lists the torrents for the selected movie, or for the chosen episode of a series.
  Future<void> findOffers() async {
    final loaded = info;
    if (loaded == null) return;
    final request = ++_listing;
    final series = loaded.item.kind == 'tv';
    offers = null;
    offersFailed = false;
    if (loaded.imdb == null) {
      offersNote = 'TMDB has no IMDb id for this title, so no magnets can be listed.';
    } else if (series && season == null) {
      offersNote = 'No episodes are listed for this series.';
    } else {
      offersNote = 'Looking for magnets…';
      notifyListeners();
      try {
        final listed = await backend.call('magnets', {
          'imdb': loaded.imdb,
          'season': series ? season : null,
          'episode': series ? episode : null,
        }) as List;
        if (request != _listing) return;
        offers = [for (final o in listed) Offer(o as Json)];
        offersNote = offers!.isEmpty ? 'No magnets found.' : '';
      } catch (error) {
        if (request != _listing) return;
        offersFailed = true;
        offersNote = '$error';
      }
    }
    notifyListeners();
  }

  /// This is the torrent, and the video in it, that the selected title has.
  bool isChosen(Offer offer) => (magnet?.contains('btih:${offer.hash}') ?? false) && _picks[selected?.key]?['file'] == offer.file;

  /// The link chosen for the selected title.
  String? get magnet => _magnets[selected?.key];

  /// There is something to play or download for the selected title.
  bool get hasSource => magnet != null || torrent != null;

  /// Gives the selected title one of its listed magnets and fetches the torrent's file list.
  Future<void> choose(Offer offer) async {
    final item = selected;
    if (item == null || busy || isChosen(offer)) return;
    if (selectedIsPlaying) unawaited(player.stop());
    _magnets[item.key] = offer.magnet;
    _picks[item.key] = {'file': offer.file, 'season': season, 'episode': episode};
    _torrents.remove(item.key);
    files = null;
    torrent = null;
    _selectedTransfer = null;
    unawaited(_saveSettings());
    await _openTorrent();
  }

  /// Takes the link away from the selected title. Its torrent stays under Downloads.
  void detachMagnet() {
    final item = selected;
    if (item == null) return;
    _magnets.remove(item.key);
    _picks.remove(item.key);
    _torrents.remove(item.key);
    files = null;
    torrent = null;
    _selectedTransfer = null;
    message = '';
    _saveSettings();
  }

  /// Adds a magnet link that belongs to no title, for the Downloads view. Returns what went
  /// wrong, or null.
  Future<String?> addMagnet(String link) async {
    try {
      await backend.call('add_magnet', {'magnet': link.trim()});
      return null;
    } catch (error) {
      return '$error';
    }
  }

  /// Fetches the file list once; null if that failed or the selection moved on.
  Future<Files?> _openTorrent() async {
    final item = selected;
    if (item == null) return null;
    if (files != null) return files;
    final known = torrent, link = _magnets[item.key];
    if (known == null && link == null) {
      message = 'Choose a magnet first.';
      notifyListeners();
      return null;
    }
    busy = true;
    message = 'Fetching the file list…';
    notifyListeners();
    try {
      final opened = Files(await (known != null
          ? backend.call('files', {'torrent': known})
          : backend.call('add_magnet', {'magnet': link})) as Json);
      // The link may have been changed while it was being fetched.
      if (_magnets[item.key] != link) return null;
      if (_torrents[item.key] != opened.hash) {
        _torrents[item.key] = opened.hash;
        await _saveSettings();
      }
      if (selected?.key != item.key) return null;
      files = opened;
      torrent = opened.torrent;
      busy = false;
      message = opened.files.isEmpty ? 'No video files in this torrent.' : '';
      notifyListeners();
      return opened;
    } catch (error) {
      if (selected?.key != item.key) return null;
      busy = false;
      message = '$error';
      notifyListeners();
      return null;
    }
  }

  // Download

  Transfer? get download => _selectedTransfer;

  bool get canStart {
    if (busy || !hasSource) return false;
    final transfer = _selectedTransfer, opened = files;
    if (transfer == null || opened == null || !transfer.active) return true;
    // Playing may have selected only one of several videos.
    return transfer.total < opened.files.fold<int>(0, (sum, f) => sum + f.size);
  }

  bool get canPause => !busy && (_selectedTransfer?.active ?? false);

  bool get canStop => !busy && torrent != null;

  /// Starts or resumes downloading all the torrent's videos.
  Future<void> startDownload() async {
    final opened = await _openTorrent();
    if (opened == null || opened.files.isEmpty) return;
    await _command('download', {'torrent': opened.torrent, 'files': [for (final f in opened.files) f.index]});
  }

  Future<void> pauseDownload() async {
    final current = torrent;
    if (current != null) await _command('set_paused', {'torrent': current, 'paused': true});
  }

  /// Ends the download and deletes its files.
  Future<void> stopDownload() async {
    final current = torrent;
    if (current == null) return;
    if (player.now?.torrent == current) await player.stop();
    if (await _command('remove', {'torrent': current, 'deleteFiles': true})) forgetTorrent(current);
  }

  Future<bool> _command(String command, Map<String, Object?> args) async {
    final item = selected;
    busy = true;
    notifyListeners();
    var worked = true;
    var problem = '';
    try {
      await backend.call(command, args);
    } catch (error) {
      worked = false;
      problem = '$error';
    }
    if (selected?.key == item?.key) {
      busy = false;
      message = problem;
    }
    await tick();
    notifyListeners();
    return worked;
  }

  /// The torrent is gone from the session.
  void forgetTorrent(int gone) {
    if (torrent != gone) return;
    torrent = null;
    files = null;
    _selectedTransfer = null;
    message = '';
    notifyListeners();
  }

  // Playback

  /// Resumes if paused; otherwise starts the title, taking the video its magnet was chosen for,
  /// or else its torrent's largest.
  Future<void> play() async {
    if (selectedIsPlaying) return player.setPaused(false);
    final opened = await _openTorrent();
    if (opened == null || opened.files.isEmpty) return;
    final wanted = _picks[selected?.key]?['file'];
    final video = opened.files.where((f) => f.index == wanted).firstOrNull ?? opened.files.reduce((a, b) => b.size > a.size ? b : a);
    await playFile(opened.torrent, video, item: selected);
  }

  Future<void> playFile(int torrent, VideoFile file, {Item? item}) async {
    busy = true;
    message = 'Starting the player…';
    notifyListeners();
    try {
      final url = await backend.call('stream_url', {'torrent': torrent, 'file': file.index}) as String;
      await player.play(NowPlaying(key: item?.key, torrent: torrent, file: file.index, title: item?.title ?? file.name), url);
      message = '';
    } catch (error) {
      message = '$error';
      status = '$error';
    }
    busy = false;
    notifyListeners();
  }

  Future<Transfer?> _progress(int? torrent) async {
    if (torrent == null) return null;
    try {
      return Transfer(torrent, await backend.call('progress', {'torrent': torrent}) as Json);
    } catch (_) {
      return null;
    }
  }

  /// Follows the downloads behind the video and the selected title.
  Future<void> tick() async {
    final item = selected;
    final playing = player.now?.torrent;
    final shown = torrent;
    if (playing == null && shown == null) {
      _selectedTransfer = null;
      return;
    }
    final behindVideo = await _progress(playing);
    final behindPanel = shown == playing ? behindVideo : await _progress(shown);
    _playingTransfer = behindVideo;
    if (selected?.key == item?.key && torrent == shown) _selectedTransfer = behindPanel;
    notifyListeners();
  }

  // Views

  void toggleDownloads() {
    showDownloads = !showDownloads;
    showLater = false;
    notifyListeners();
  }

  void toggleWatchLater() {
    showLater = !showLater;
    showDownloads = false;
    notifyListeners();
  }
}
