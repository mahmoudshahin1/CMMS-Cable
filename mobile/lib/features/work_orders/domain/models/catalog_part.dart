class CatalogPart {
  final String id;
  final String code;
  final String name;
  final String unit;
  final double onHand;
  final double reorderLevel;
  final double? unitCost;

  /// Where it lies in the store.
  final String? location;
  final bool isActive;

  const CatalogPart({
    required this.id,
    required this.code,
    required this.name,
    required this.unit,
    required this.onHand,
    required this.reorderLevel,
    this.unitCost,
    this.location,
    this.isActive = true,
  });

  bool get isPiece => unit == 'piece';

  factory CatalogPart.fromJson(Map<String, dynamic> json) {
    return CatalogPart(
      id: (json['id'] ?? '').toString(),
      code: (json['part_code'] ?? json['code'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      unit: (json['unit'] ?? 'piece').toString(),
      onHand: _toDouble(json['quantity_on_hand'] ?? json['onHand']) ?? 0,
      reorderLevel:
          _toDouble(json['reorder_level'] ?? json['reorderLevel']) ?? 0,
      unitCost: _toDouble(json['unit_cost'] ?? json['unitCost']),
      location: json['location'] as String?,
      isActive: json['is_active'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'part_code': code,
        'name': name,
        'unit': unit,
        'quantity_on_hand': onHand,
        'reorder_level': reorderLevel,
        'unit_cost': unitCost,
        'location': location,
        'is_active': isActive,
      };

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }
}
