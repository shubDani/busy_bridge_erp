import 'item_model.dart';
import '../utils/unit_helper.dart';

class StockBatchItem {
  final ItemModel item;
  final double quantity;
  final String unit;
  final double effectiveQty;
  final String effectiveUnit;
  final bool wasConverted;
  final String conversionNote;

  StockBatchItem({
    required this.item,
    required this.quantity,
    String? unit,
  })  : unit = UnitHelper.normalize(unit ?? item.unit),
        effectiveUnit = UnitHelper.canConvert(unit ?? item.unit, item.unit)
            ? UnitHelper.normalize(item.unit)
            : UnitHelper.normalize(unit ?? item.unit),
        wasConverted = UnitHelper.canConvert(unit ?? item.unit, item.unit) &&
            UnitHelper.normalize(unit ?? item.unit) != UnitHelper.normalize(item.unit),
        effectiveQty = UnitHelper.convert(
          qty: quantity,
          fromUnit: unit ?? item.unit,
          toUnit: item.unit,
        ).convertedQty,
        conversionNote = UnitHelper.convert(
          qty: quantity,
          fromUnit: unit ?? item.unit,
          toUnit: item.unit,
        ).explanation;
}
