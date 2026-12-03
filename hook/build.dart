import 'package:code_assets/code_assets.dart';
import 'package:flutter_gpu_shaders/build.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Compiles src/particles.c and the Flutter GPU shaders as part of every
/// `flutter run` / `flutter build`.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await buildShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'bike.shaderbundle.json',
    );

    // Web has no native code.
    if (!input.config.buildCodeAssets) return;

    await CBuilder.library(
      name: 'limit_push_particles',
      assetName: 'simulation/step_native.dart',
      sources: ['src/particles.c'],
      // Lets clang vectorize the sqrt (no errno to set).
      flags: ['-fno-math-errno'],
    ).run(input: input, output: output);
  });
}
