import 'package:equatable/equatable.dart';
import 'package:hive/hive.dart';

@HiveType(typeId: 11)
class SparePartModel extends Equatable {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String partNumber;

  @HiveField(2)
  final String name;

  @HiveField(3)
  final double quantityUsed;

  @HiveField(4)
  final double? unitCost;

  /// Given back to the store, out of [quantityUsed].
  @HiveField(5)
  final double returnedQuantity;

  const SparePartModel({
    required this.id,
    required this.partNumber,
    required this.name,
    required this.quantityUsed,
    this.unitCost,
    this.returnedQuantity = 0,
  });

  /// What stayed in the machine.
  double get keptQuantity => quantityUsed - returnedQuantity;

  SparePartModel copyWith({
    String? id,
    String? partNumber,
    String? name,
    double? quantityUsed,
    double? unitCost,
    double? returnedQuantity,
  }) {
    return SparePartModel(
      id: id ?? this.id,
      partNumber: partNumber ?? this.partNumber,
      name: name ?? this.name,
      quantityUsed: quantityUsed ?? this.quantityUsed,
      unitCost: unitCost ?? this.unitCost,
      returnedQuantity: returnedQuantity ?? this.returnedQuantity,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'partNumber': partNumber,
      'name': name,
      'quantityUsed': quantityUsed,
      'unitCost': unitCost,
      'returnedQuantity': returnedQuantity,
    };
  }

  factory SparePartModel.fromJson(Map<String, dynamic> json) {
    return SparePartModel(
      id: json['id'] as String,
      partNumber: json['partNumber'] as String,
      name: json['name'] as String,
      quantityUsed: (json['quantityUsed'] as num).toDouble(),
      unitCost: (json['unitCost'] as num?)?.toDouble(),
      returnedQuantity: (json['returnedQuantity'] as num?)?.toDouble() ?? 0,
    );
  }

  @override
  List<Object?> get props =>
      [id, partNumber, name, quantityUsed, unitCost, returnedQuantity];
}

/// `3` for a whole number, `2.5` otherwise.
String formatQuantity(double value) {
  final rounded = double.parse(value.toStringAsFixed(2));
  return rounded == rounded.truncateToDouble()
      ? '${rounded.toInt()}'
      : '$rounded';
}
