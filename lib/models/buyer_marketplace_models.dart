class StagePhoto {
  /// Server id of the photo (needed to delete it). Null when the backend did
  /// not send one.
  final String? id;
  final String stage;
  final String stageLabel;
  final String? takenOn;
  final String? caption;
  final String? photoUrl;

  StagePhoto({
    this.id,
    required this.stage,
    required this.stageLabel,
    this.takenOn,
    this.caption,
    this.photoUrl,
  });

  /// Growth stages the backend accepts, in season order.
  static const Map<String, String> stageLabels = {
    'land_preparation': 'Land Preparation',
    'planting': 'Planting',
    'growing': 'Growing',
    'harvesting': 'Harvesting',
    'packing': 'Packing',
  };

  /// Readable name for a stage key, e.g. "land_preparation" -> "Land Preparation".
  static String labelFor(String stage) {
    final key = stage.trim().toLowerCase();
    final known = stageLabels[key];
    if (known != null) return known;
    if (key.isEmpty) return 'Growth photo';
    return key
        .split(RegExp(r'[_\s]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  bool get hasPhoto => photoUrl != null && photoUrl!.isNotEmpty;
  bool get canDelete => id != null && id!.isNotEmpty;

  factory StagePhoto.fromJson(Map<String, dynamic> json) {
    String? text(dynamic v) {
      if (v == null) return null;
      final s = v.toString().trim();
      return (s.isEmpty || s == 'null') ? null : s;
    }

    String? nestedUrl(dynamic v) {
      if (v is Map) return text(v['url'] ?? v['photo_url'] ?? v['image_url']);
      return text(v);
    }

    final stage = text(json['stage']) ?? '';
    return StagePhoto(
      id: text(json['photo_id'] ?? json['id'] ?? json['stage_photo_id']),
      stage: stage,
      stageLabel: text(json['stage_label']) ?? labelFor(stage),
      takenOn: text(json['taken_on'] ?? json['taken_at']),
      caption: text(json['caption']),
      photoUrl: text(json['photo_url']) ??
          text(json['url']) ??
          text(json['image_url']) ??
          nestedUrl(json['photo']) ??
          nestedUrl(json['image']),
    );
  }

  Map<String, dynamic> toJson() => {
    if (id != null) 'photo_id': id,
    'stage': stage,
    'stage_label': stageLabel,
    'taken_on': takenOn,
    'caption': caption,
    'photo_url': photoUrl,
  };
}

class PaginatedResult<T> {
  final int count;
  final String? next;
  final String? previous;
  final List<T> results;

  PaginatedResult({
    required this.count,
    this.next,
    this.previous,
    required this.results,
  });
}
