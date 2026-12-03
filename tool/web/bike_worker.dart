import 'dart:js_interop';

import 'package:limit_push/experiments/street_bike/model.dart';
import 'package:limit_push/experiments/street_bike/solid.dart';
import 'package:limit_push/experiments/street_bike/transformation.dart';
import 'package:limit_push/experiments/street_bike/worker_message.dart';
import 'package:web/web.dart' as web;

@JS('self')
external web.DedicatedWorkerGlobalScope get _self;

/// Builds the bike and bakes the light of the 'bike' or the 'robot'.
void main() {
  _self.onmessage = (web.MessageEvent event) {
    final model = buildMesh();
    if ((event.data as JSString).toDart == 'robot') {
      final light = bake(model, Transformation(model.parts).standing);
      _self.postMessage(BakedMessage(light: light.toJS));
      return;
    }
    _self.postMessage(
      BakedMessage(
        light: bake(model, null).toJS,
        vertices: model.vertices.toJS,
        indices: model.indices.toJS,
        parts: [
          for (final part in model.parts)
            PartMessage(
              name: part.name,
              side: part.side,
              x: part.center.x,
              y: part.center.y,
              z: part.center.z,
              robot: part.robot,
            ),
        ].toJS,
      ),
    );
  }.toJS;
}
