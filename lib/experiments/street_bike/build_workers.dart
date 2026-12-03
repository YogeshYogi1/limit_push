import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../v3.dart';
import 'model.dart';
import 'solid.dart';
import 'worker_message.dart';

/// The web has no isolates, so `tool/web/bike_worker.dart` does the work.
/// Each worker makes its own copy of the mesh.
Future<ModelData> buildBike() async {
  final (bike, robot) = await (_ask('bike'), _ask('robot')).wait;
  return withLight(
    ModelData(bike.vertices!.toDart, bike.indices!.toDart, [
      for (final part in bike.parts!.toDart)
        Part(
          part.name,
          part.side,
          V3(part.x, part.y, part.z),
          robot: part.robot,
        ),
    ]),
    bike.light.toDart,
    robot.light.toDart,
  );
}

Future<BakedMessage> _ask(String what) async {
  final worker = web.Worker('bike_worker.js'.toJS);
  final answer = Completer<BakedMessage>();
  worker.onmessage = (web.MessageEvent event) {
    answer.complete(event.data as BakedMessage);
  }.toJS;
  worker.onerror = (web.Event event) {
    if (!answer.isCompleted) {
      answer.completeError(StateError('The bike worker failed.'));
    }
  }.toJS;
  worker.postMessage(what.toJS);
  try {
    return await answer.future;
  } finally {
    worker.terminate();
  }
}
