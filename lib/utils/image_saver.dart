/// Saves a chat image to the device: the photo gallery on Android/iOS/macOS/
/// Windows, or a browser download on web.
library;

export 'image_saver/image_saver_stub.dart'
    if (dart.library.js_interop) 'image_saver/image_saver_web.dart'
    if (dart.library.io) 'image_saver/image_saver_io.dart';
