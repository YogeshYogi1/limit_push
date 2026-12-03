import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

vm.Matrix4 viewProjection(
  vm.Vector3 eye,
  vm.Vector3 target,
  double fieldOfView,
  double aspect,
) =>
    _projection(fieldOfView, aspect) *
            vm.makeViewMatrix(eye, target, vm.Vector3(0, 1, 0))
        as vm.Matrix4;

/// A perspective projection with depth from 0 to 1.
vm.Matrix4 _projection(double fieldOfView, double aspect) {
  const near = 100.0;
  const far = 16000.0;
  final f = 1 / math.tan(fieldOfView / 2);
  return vm.Matrix4.zero()
    ..setEntry(0, 0, f / aspect)
    ..setEntry(1, 1, f)
    ..setEntry(2, 2, far / (near - far))
    ..setEntry(2, 3, near * far / (near - far))
    ..setEntry(3, 2, -1);
}
