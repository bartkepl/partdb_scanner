double _toDouble(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0;

double? _toNullableDouble(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');

int _toInt(dynamic v) => v is int ? v : int.tryParse(v?.toString() ?? '') ?? 0;

class PartLot {
  final int id;
  final String locationName;
  final String locationIri;
  final String description;
  String comment;
  final bool instockUnknown;
  double amount;

  PartLot({
    required this.id,
    required this.locationName,
    required this.locationIri,
    required this.amount,
    this.description = '',
    this.comment = '',
    this.instockUnknown = false,
  });

  factory PartLot.fromJson(Map<String, dynamic> json) {
    final loc = json['storage_location'];
    final locMap = loc is Map ? loc : <String, dynamic>{};
    int locIdInt = _toInt(locMap['id']);
    if (locIdInt == 0 && loc is String) {
      // IRI string like /api/storage_locations/5
      locIdInt = int.tryParse(RegExp(r'/(\d+)$').firstMatch(loc)?.group(1) ?? '') ?? 0;
    }
    return PartLot(
      id: _toInt(json['id']),
      locationName: locMap['name']?.toString() ?? '—',
      locationIri: locIdInt != 0 ? '/api/storage_locations/$locIdInt' : '',
      amount: _toDouble(json['amount']),
      description: json['description']?.toString() ?? '',
      comment: json['comment']?.toString() ?? '',
      instockUnknown: json['instock_unknown'] == true,
    );
  }
}

class PartParameter {
  final int id;
  final String name;
  String value;
  final String unit;

  /// API field the app can write back to ('value_text' or 'value_typical'),
  /// or null when the parameter is a min/max range that can only be edited
  /// in the Part-DB web UI.
  final String? editableField;

  /// Raw value of [editableField], suitable for an edit field.
  final String editableValue;

  PartParameter({
    required this.id,
    required this.name,
    required this.value,
    required this.unit,
    this.editableField,
    this.editableValue = '',
  });

  factory PartParameter.fromJson(Map<String, dynamic> json) {
    final text = json['value_text']?.toString() ?? '';
    final typical = _toNullableDouble(json['value_typical']);
    final min = _toNullableDouble(json['value_min']);
    final max = _toNullableDouble(json['value_max']);
    final formatted = json['formatted']?.toString() ?? '';

    String value;
    if (formatted.isNotEmpty) {
      value = formatted;
    } else if (text.isNotEmpty) {
      value = text;
    } else if (typical != null) {
      value = _num(typical);
    } else if (min != null || max != null) {
      value = '${min != null ? _num(min) : ''} ... ${max != null ? _num(max) : ''}'.trim();
    } else {
      value = '';
    }

    final hasNumbers = typical != null || min != null || max != null;
    String? editableField;
    String editableValue = '';
    if (!hasNumbers) {
      editableField = 'value_text';
      editableValue = text;
    } else if (text.isEmpty && min == null && max == null) {
      editableField = 'value_typical';
      editableValue = _num(typical!);
    }

    final unit = json['unit'] is Map
        ? (json['unit']['name']?.toString() ?? '')
        : json['unit']?.toString() ?? '';

    return PartParameter(
      id: _toInt(json['id']),
      name: json['name']?.toString() ?? '',
      value: value,
      unit: unit,
      editableField: editableField,
      editableValue: editableValue,
    );
  }

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

class Part {
  final int id;
  final String name;
  final String partNumber;
  final String unit;
  final double minAmount;
  final String description;
  final String comment;
  String category;
  int categoryId;
  String manufacturer;
  final String tags;
  final String lastModified;
  final List<PartLot> partLots;
  final List<PartParameter> parameters;
  final bool needsReview;

  Part({
    required this.id,
    required this.name,
    required this.partNumber,
    required this.unit,
    this.minAmount = 0,
    this.description = '',
    this.comment = '',
    this.category = '',
    this.categoryId = 0,
    this.manufacturer = '',
    this.tags = '',
    this.lastModified = '',
    required this.partLots,
    required this.parameters,
    this.needsReview = false,
  });

  double get totalStock => partLots
      .where((l) => !l.instockUnknown)
      .fold(0.0, (sum, l) => sum + l.amount);

  /// True if any lot has an unknown amount — the total is then not reliable.
  bool get hasUnknownStock => partLots.any((l) => l.instockUnknown);

  bool get isLowStock => minAmount > 0 && !hasUnknownStock && totalStock < minAmount;

  factory Part.fromJson(Map<String, dynamic> json) {
    final id = _toInt(json['id']);

    final name = json['name']?.toString() ?? '';
    final partNumber = json['ipn']?.toString() ?? '';

    final unit = json['partUnit'] is Map
        ? (json['partUnit']['name']?.toString() ?? '')
        : json['unit'] is Map
            ? (json['unit']['name']?.toString() ?? '')
            : '';

    // Part-DB serializes this field as "minamount".
    final minAmount = _toDouble(json['minamount'] ?? json['minAmount']);

    final description = json['description']?.toString() ?? '';
    final comment = json['comment']?.toString() ?? '';
    final tags = json['tags']?.toString() ?? '';

    String category = '';
    int categoryId = 0;
    if (json['category'] is Map) {
      category = json['category']['name']?.toString() ?? '';
      categoryId = _toInt(json['category']['id']);
    } else if (json['category'] is String) {
      final s = json['category'] as String;
      // IRI string like /api/categories/42 — extract id from end
      final match = RegExp(r'/(\d+)$').firstMatch(s);
      if (match != null) {
        categoryId = int.tryParse(match.group(1)!) ?? 0;
      } else if (!s.startsWith('/api/') && !s.startsWith('http')) {
        category = s;
      }
    }

    String manufacturer = '';
    if (json['manufacturer'] is Map) {
      manufacturer = json['manufacturer']['name']?.toString() ?? '';
    } else if (json['manufacturer'] is String) {
      final s = json['manufacturer'] as String;
      if (!s.startsWith('/api/') && !s.startsWith('http')) manufacturer = s;
    }

    final List<PartLot> lots = [];
    if (json['partLots'] is List) {
      for (final lot in json['partLots']) {
        if (lot is Map) lots.add(PartLot.fromJson(Map<String, dynamic>.from(lot)));
      }
    }

    final List<PartParameter> params = [];
    if (json['parameters'] is List) {
      for (final p in json['parameters']) {
        if (p is Map) {
          final casted = p.map((key, value) => MapEntry(key.toString(), value));
          params.add(PartParameter.fromJson(casted));
        }
      }
    }

    return Part(
      id: id,
      name: name,
      partNumber: partNumber,
      unit: unit,
      minAmount: minAmount,
      description: description,
      comment: comment,
      category: category,
      categoryId: categoryId,
      manufacturer: manufacturer,
      tags: tags,
      lastModified: json['lastModified']?.toString() ?? '',
      partLots: lots,
      parameters: params,
      needsReview: json['needs_review'] as bool? ?? false,
    );
  }
}

class StorageLocation {
  final int id;
  final String name;
  final String fullPath;

  String get iri => '/api/storage_locations/$id';

  StorageLocation({required this.id, required this.name, required this.fullPath});

  factory StorageLocation.fromJson(Map<String, dynamic> json) {
    return StorageLocation(
      id: _toInt(json['id']),
      name: json['name']?.toString() ?? '',
      fullPath: json['full_path']?.toString() ?? json['name']?.toString() ?? '',
    );
  }

  @override
  bool operator ==(Object other) => other is StorageLocation && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => fullPath.isNotEmpty ? fullPath : name;
}
