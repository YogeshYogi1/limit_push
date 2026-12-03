/// Modelling and baking take a moment, so this keeps them off the UI thread.
/// The light of the bike and that of the robot are baked side by side.
library;

export 'build_isolates.dart' if (dart.library.js_interop) 'build_workers.dart';
