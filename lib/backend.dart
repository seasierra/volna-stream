/// The Rust core, loaded as a library and spoken to over its private loopback address.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

abstract class Backend {
  Future<dynamic> call(String command, [Map<String, Object?> args = const {}]);
}

class BackendError implements Exception {
  BackendError(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef _Start = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _Free = void Function(Pointer<Utf8>);

class CoreBackend implements Backend {
  CoreBackend._(this._base);
  final String _base;
  final _client = http.Client();

  static CoreBackend start({required String dataDir, required String settingsPath}) {
    final library = DynamicLibrary.open(p.join(p.dirname(Platform.resolvedExecutable), 'volna_core.dll'));
    final start = library.lookupFunction<_Start, _Start>('volna_start');
    final free = library.lookupFunction<_FreeNative, _Free>('volna_free');
    final options = jsonEncode({'data_dir': dataDir, 'settings_path': settingsPath}).toNativeUtf8();
    final answer = start(options);
    calloc.free(options);
    final decoded = jsonDecode(answer.toDartString()) as Map<String, dynamic>;
    free(answer);
    final base = decoded['base'] as String?;
    if (base == null) throw BackendError('The app could not start: ${decoded['error']}');
    return CoreBackend._(base);
  }

  @override
  Future<dynamic> call(String command, [Map<String, Object?> args = const {}]) async {
    final response = await _client.post(
      Uri.parse('$_base/$command'),
      headers: const {'content-type': 'application/json'},
      body: jsonEncode(args),
    );
    final text = utf8.decode(response.bodyBytes);
    if (response.statusCode != 200) throw BackendError(text);
    return jsonDecode(text);
  }
}
