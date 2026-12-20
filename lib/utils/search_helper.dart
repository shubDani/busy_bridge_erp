import '../models/item_model.dart';
import 'utils.dart' as u;

class SearchHelper {
  static List<ItemModel> filter(List<ItemModel> items, String query, {int? limit}) {
    return u.SearchHelper.filter(items, query, limit: limit);
  }
}