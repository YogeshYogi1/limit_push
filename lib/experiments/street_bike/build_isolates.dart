import 'dart:isolate';

import 'model.dart';
import 'solid.dart';
import 'transformation.dart';

Future<ModelData> buildBike() async {
  final model = await Isolate.run(buildMesh);
  final (bike, robot) = await (
    Isolate.run(() => bake(model, null)),
    Isolate.run(() => bake(model, Transformation(model.parts).standing)),
  ).wait;
  return withLight(model, bike, robot);
}
