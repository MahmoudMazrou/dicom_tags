import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds the C shim together with the vendored OpenJPEG sources into one
/// shared library, `package:dicom_tags/src/codecs/native/bindings.dart`.
Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final openjpeg = input.packageRoot.resolve('src/third_party/openjpeg/');
    final sources = [
      'src/dicom_tags_codecs.c',
      for (final entity in Directory.fromUri(openjpeg).listSync())
        if (entity.path.endsWith('.c'))
          'src/third_party/openjpeg/${entity.uri.pathSegments.last}',
    ]..sort();

    final os = input.config.code.targetOS;
    final builder = CBuilder.library(
      name: input.packageName,
      assetName: 'src/codecs/native/bindings.dart',
      sources: sources,
      includes: ['src/config', 'src/third_party/openjpeg'],
      defines: {
        // OpenJPEG is linked statically into this library: no dllexport.
        'OPJ_STATIC': null,
        // OpenJPEG asserts on some malformed streams; a decoder must return
        // an error instead of aborting, also in debug builds.
        'NDEBUG': null,
        // Thread support of opj_codec_set_threads: Win32 threads on Windows,
        // pthreads everywhere else (bionic and Apple libc include them).
        if (os == OS.windows) 'MUTEX_win32': null else 'MUTEX_pthread': null,
      },
      flags: [
        // Keep the opj_* symbols private so they never clash with another
        // copy of OpenJPEG loaded into the same process.
        if (os != OS.windows) '-fvisibility=hidden',
      ],
      libraries: [
        if (os == OS.linux || os == OS.android) 'm',
        if (os == OS.linux) 'pthread',
      ],
      optimizationLevel: OptimizationLevel.o3,
    );
    await builder.run(
      input: input,
      output: output,
      logger: Logger('')
        ..level = Level.WARNING
        ..onRecord.listen((record) => stderr.writeln(record.message)),
    );
  });
}
