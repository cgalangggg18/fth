import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A network image cached by its address without the query string.
///
/// Photos from the server's storage come as presigned links whose signature
/// (the `?X-Amz-…` part) changes on every list load, so a plain
/// [NetworkImage] downloads every photo again on each refresh. A stored
/// photo never changes under the same path (a replaced photo gets a new
/// name), so caching by the path is safe and saves the download.
@immutable
class StableNetworkImage extends ImageProvider<StableNetworkImage> {
  final String url;
  final double scale;

  const StableNetworkImage(this.url, {this.scale = 1.0});

  /// The address without its query string, e.g. https://host/farmers/7/crops/x.jpg.
  String get cacheKey {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasQuery) return url;
    return uri.replace(query: '').toString().replaceFirst(RegExp(r'\?$'), '');
  }

  @override
  Future<StableNetworkImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<StableNetworkImage>(this);

  @override
  ImageStreamCompleter loadImage(StableNetworkImage key, ImageDecoderCallback decode) {
    final inner = NetworkImage(key.url, scale: key.scale);
    // ignore: invalid_use_of_protected_member
    return inner.loadImage(inner, decode);
  }

  @override
  bool operator ==(Object other) => other is StableNetworkImage && other.cacheKey == cacheKey && other.scale == scale;

  @override
  int get hashCode => Object.hash(cacheKey, scale);

  @override
  String toString() => 'StableNetworkImage("$cacheKey", scale: $scale)';
}
