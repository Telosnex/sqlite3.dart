import 'dart:io';

import 'patch_sqlite3mc.dart' as patch;
import 'wasm_symbols.dart' as symbols;

/// From the fork root: dart sqlite3_wasm_build/tool/build_query_wasm.dart
/// /path/to/wasi-sdk /path/to/chat_query.wasm
void main(List<String> args) {
  if (args.length != 2)
    throw ArgumentError('Expected WASI SDK and output path');
  final temp = Directory.systemTemp.createTempSync('query-wasm-');
  try {
    const base = 'sqlite3/src/sqlite3mc/sqlite3mc_amalgamation';
    final source = File('$base.c').copySync('${temp.path}/sqlite3mc.c');
    File('$base.h').copySync('${temp.path}/sqlite3.h');
    patch.main([source.path]);
    final exports = '${temp.path}/exports.txt';
    symbols.main([exports, '--stream']);
    const dir = 'sqlite3_wasm_build/src';
    final result = Process.runSync('${args.first}/bin/clang', [
      '--target=wasm32-wasip1',
      '-std=c23',
      '-Oz',
      '-flto',
      '-DNDEBUG',
      '-I$dir',
      '-I${temp.path}',
      '-D_HAVE_SQLITE_CONFIG_H',
      '-D__WASM__',
      '-DSQLITE_ENABLE_SESSION',
      '-DSQLITE_ENABLE_PREUPDATE_HOOK',
      '-DSQLITE3MC_WASM_USE_GETENTROPY=1',
      '-DHAVE_CIPHER_CHACHA20=1',
      for (final cipher in [
        'AES_128_CBC',
        'AES_256_CBC',
        'SQLCIPHER',
        'RC4',
        'ASCON128',
        'AEGIS',
        'AES256GCM',
      ])
        '-DHAVE_CIPHER_$cipher=0',
      '-mcpu=generic',
      '-mexec-model=reactor',
      '-fno-stack-protector',
      '-fno-stack-clash-protection',
      '-Wl,--strip-all',
      '-Wl,--max-memory=67108864',
      for (final name in [
        'os_web',
        'helpers',
        'external_objects',
        'getentropy',
      ])
        '$dir/$name.c',
      'sqlite3/src/sqlite3mc/dart_stream.c',
      source.path,
      '@$exports',
      '-o',
      args.last,
    ]);
    stderr.write(result.stderr);
    exitCode = result.exitCode;
  } finally {
    temp.deleteSync(recursive: true);
  }
}
