import 'dart:js_interop';

/// What a bike worker sends back. The one for the robot only sends the light.
extension type BakedMessage._(JSObject _) implements JSObject {
  external factory BakedMessage({
    JSFloat32Array light,
    JSFloat32Array? vertices,
    JSUint32Array? indices,
    JSArray<PartMessage>? parts,
  });

  external JSFloat32Array get light;
  external JSFloat32Array? get vertices;
  external JSUint32Array? get indices;
  external JSArray<PartMessage>? get parts;
}

extension type PartMessage._(JSObject _) implements JSObject {
  external factory PartMessage({
    String name,
    int side,
    double x,
    double y,
    double z,
    bool robot,
  });

  external String get name;
  external int get side;
  external double get x;
  external double get y;
  external double get z;
  external bool get robot;
}
