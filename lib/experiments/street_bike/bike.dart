import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'build.dart';
import 'detail.dart';
import 'livery.dart';
import 'renderer.dart';
import 'solid.dart';
import 'transformation.dart';

/// The finished bike, which takes a few seconds to build.
class Bike {
  const Bike._(this.model, this.renderer, this.transformation);

  final ModelData model;
  final ModelRenderer renderer;
  final Transformation transformation;

  static Future<Bike>? _loading;

  /// Builds it the first time. Later calls share that one.
  static Future<Bike> load() async {
    try {
      return await (_loading ??= _build());
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  static Future<Bike> _build() async {
    final model = await buildBike();
    final livery = await paintLivery();
    final detail = await paintDetail();
    final renderer = await ModelRenderer.create(
      model,
      livery: livery,
      detail: detail,
    );
    livery.dispose();
    detail.dispose();
    return Bike._(model, renderer, Transformation(model.parts));
  }
}

/// Stands in for the bike until it is there, or says why it is not.
class BikePlaceholder extends StatelessWidget {
  const BikePlaceholder({super.key, this.error});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFE9EAED),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            error == null
                ? 'Building the bike…'
                : kIsWeb
                ? 'This needs a browser with WebGL 2.\n\n$error'
                : 'This needs Flutter GPU. Stop the app and start it again '
                      'with flutter run.\n\n$error',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF55585F)),
          ),
        ),
      ),
    );
  }
}
