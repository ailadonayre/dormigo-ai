import 'package:dormigo/models/pantry_item.dart';
import 'package:dormigo/providers/pantry_provider.dart';
import 'package:dormigo/services/waste_risk_service.dart';
import 'package:flutter_test/flutter_test.dart';

// Guest mode (Supabase not initialised): removals stay in memory but still
// update past_waste_rate, which feeds the risk model.
void main() {
  setUp(() {
    WasteRiskService.instance.model = const WasteRiskModel(
      intercept: -2,
      weights: {'past_waste_rate': 4},
    );
  });
  tearDown(() => WasteRiskService.instance.model = null);

  Future<PantryProvider> pantryWith(List<String> names) async {
    final p = PantryProvider();
    for (final n in names) {
      await p.addNewItem(
        name: n,
        category: FoodCategory.vegetables,
        quantity: 1,
        unit: 'pcs',
        storageLocation: StorageLocation.fridge,
      );
    }
    return p;
  }

  test('cold start uses 0.3, then discarded / total', () async {
    final p = await pantryWith(['Carrot', 'Kale', 'Leek']);
    expect(p.pastWasteRate(FoodCategory.vegetables), 0.3);

    final ids = p.items.map((i) => i.id).toList();
    await p.resolveItem(ids[0], RemovalOutcome.discarded);
    await p.resolveItem(ids[1], RemovalOutcome.used);

    expect(p.items.map((i) => i.name), ['Leek']);
    expect(p.pastWasteRate(FoodCategory.vegetables), 0.5);
    expect(p.pastWasteRate(FoodCategory.dairy), 0.3);
  });

  test('risk rises with waste history and high-risk items go to Use First',
      () async {
    final p = await pantryWith(['Carrot', 'Kale', 'Leek']);
    final leek = p.items.last;
    expect(p.riskFor(leek)!.level, isNot(WasteRiskLevel.high));
    expect(p.useFirstItems, isEmpty); // no expiry dates, not high risk yet

    for (final i in p.items.take(2).toList()) {
      await p.resolveItem(i.id, RemovalOutcome.discarded);
    }
    // rate 1.0 -> sigmoid(-2 + 4) ≈ 0.88
    expect(p.riskFor(leek)!.level, WasteRiskLevel.high);
    expect(p.useFirstItems.map((i) => i.name), ['Leek']);
  });

  test('deleting by mistake does not count toward waste history', () async {
    final p = await pantryWith(['Carrot']);
    await p.deleteItem(p.items.single.id);
    expect(p.pastWasteRate(FoodCategory.vegetables), 0.3);
  });

  test('reads parent-schema rows (created_at, capitalised defaults)', () {
    final item = PantryItem.fromMap({
      'id': 'abc',
      'name': 'Rice',
      'category': 'Other',
      'quantity': 1,
      'unit': 'pcs',
      'expiry_date': null,
      'storage_location': 'Shelf',
      'status': 'active',
      'created_at': '2026-12-01T08:00:00+00:00',
    });
    expect(item.category, FoodCategory.other);
    expect(item.storageLocation, StorageLocation.shelf);
    expect(item.addedAt.toUtc(), DateTime.utc(2026, 12, 1, 8));
  });
}
