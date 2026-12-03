import '../../../domain/models/catalog_part.dart';

/// Holds the current multi-selection of catalog spare parts and validates
/// quantities before submission.
class PartsSelection {
  final Map<String, double> qtyById;

  PartsSelection([Map<String, double>? initial])
      : qtyById = Map<String, double>.from(initial ?? const {});

  bool contains(String id) => qtyById.containsKey(id);

  int get count => qtyById.length;

  void toggle(CatalogPart part) {
    if (qtyById.containsKey(part.id)) {
      qtyById.remove(part.id);
    } else {
      qtyById[part.id] = 1.0;
    }
  }

  void setQty(String id, double qty) {
    qtyById[id] = qty;
  }

  bool isOverStock(CatalogPart part) {
    final qty = qtyById[part.id];
    if (qty == null || qty.isNaN) return false;
    return qty > part.onHand;
  }

  /// Returns a localization error key if any selected quantity is invalid,
  /// or `null` when the selection is ready to submit.
  String? validate(Map<String, CatalogPart> byId) {
    if (qtyById.isEmpty) return 'parts_err_empty';
    for (final entry in qtyById.entries) {
      final qty = entry.value;
      if (qty.isNaN || qty <= 0) {
        return 'parts_err_qty';
      }
      final part = byId[entry.key];
      if (part != null && part.isPiece && qty != qty.truncateToDouble()) {
        return 'parts_err_integer';
      }
    }
    return null;
  }

  List<({CatalogPart part, double qty})> toItems(
    Map<String, CatalogPart> byId,
  ) {
    final out = <({CatalogPart part, double qty})>[];
    for (final entry in qtyById.entries) {
      final part = byId[entry.key];
      if (part != null) {
        out.add((part: part, qty: entry.value));
      }
    }
    return out;
  }
}
