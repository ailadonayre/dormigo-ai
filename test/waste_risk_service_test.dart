import 'dart:convert';
import 'dart:io';

import 'package:dormigo/models/pantry_item.dart';
import 'package:dormigo/services/waste_risk_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Person 1's handoff files. Drop them in to check the app against the model.
const modelPath = 'assets/models/waste_risk_model.json';
const testCasesPath = 'test/fixtures/waste_risk_test_cases.json';

WasteRiskModel loadModel() => WasteRiskModel.fromJson(
  jsonDecode(File(modelPath).readAsStringSync()) as Map<String, dynamic>,
);

void main() {
  group('level thresholds (contract)', () {
    test('high >= 0.6, medium 0.3 to < 0.6, low < 0.3', () {
      expect(WasteRiskLevel.fromRisk(0.6), WasteRiskLevel.high);
      expect(WasteRiskLevel.fromRisk(0.99), WasteRiskLevel.high);
      expect(WasteRiskLevel.fromRisk(0.5999), WasteRiskLevel.medium);
      expect(WasteRiskLevel.fromRisk(0.3), WasteRiskLevel.medium);
      expect(WasteRiskLevel.fromRisk(0.2999), WasteRiskLevel.low);
      expect(WasteRiskLevel.fromRisk(0.0), WasteRiskLevel.low);
    });
  });

  group('WasteRiskInput.fromItem', () {
    final now = DateTime(2026, 12, 7, 15, 30);

    test('maps PantryItem fields to the contract input', () {
      final item = PantryItem(
        id: '1',
        name: 'Spinach',
        category: FoodCategory.vegetables,
        quantity: 1,
        unit: 'pcs',
        expiryDate: DateTime(2026, 12, 11),
        storageLocation: StorageLocation.fridge,
        addedAt: DateTime(2026, 12, 4, 23, 0),
      );
      final input = WasteRiskInput.fromItem(
        item,
        pastWasteRate: 0.75,
        now: now,
      );
      expect(input.toJson(), {
        'category': 'vegetables',
        'storage_location': 'fridge',
        'days_until_expiry': 4,
        'days_since_added': 3,
        'quantity': 1.0,
        'past_waste_rate': 0.75,
      });
    });

    test(
      'no expiry date -> 30; cold start rate -> 0.3; expired is negative',
      () {
        final noDate = PantryItem(
          id: '2',
          name: 'Rice',
          category: FoodCategory.grains,
          quantity: 2,
          unit: 'kg',
          addedAt: now,
        );
        final a = WasteRiskInput.fromItem(noDate, now: now);
        expect(a.daysUntilExpiry, 30);
        expect(a.daysSinceAdded, 0);
        expect(a.pastWasteRate, 0.3);

        final expired = noDate.copyWith(expiryDate: DateTime(2026, 12, 5));
        expect(WasteRiskInput.fromItem(expired, now: now).daysUntilExpiry, -2);
      },
    );

    test('days_since_added is never negative', () {
      final future = PantryItem(
        id: '3',
        name: 'Milk',
        category: FoodCategory.dairy,
        quantity: 1,
        unit: 'L',
        addedAt: DateTime(2026, 12, 9),
      );
      expect(WasteRiskInput.fromItem(future, now: now).daysSinceAdded, 0);
    });
  });

  group('bundled model', () {
    test('loads and returns a risk in [0, 1] for the contract example', () {
      final out = loadModel().predict(
        WasteRiskInput.fromJson({
          'category': 'vegetables',
          'storage_location': 'fridge',
          'days_until_expiry': 4,
          'days_since_added': 3,
          'quantity': 1,
          'past_waste_rate': 0.75,
        }),
      );
      expect(out.risk, inInclusiveRange(0.0, 1.0));
      expect(out.level, WasteRiskLevel.fromRisk(out.risk));
    });

    test('rejects unsupported model types', () {
      expect(
        () => WasteRiskModel.fromJson({'type': 'tree', 'intercept': 0}),
        throwsFormatException,
      );
    });
  });

  // Person 1's 10 test cases. Accepts either
  //   {"input": {...}, "expected": {"risk": 0.72, "level": "high"}}
  // or a flat object with the six inputs plus "risk"/"level"
  // (or "expected_risk"/"expected_level").
  final casesFile = File(testCasesPath);
  test(
    "matches Person 1's test cases",
    () {
      final model = loadModel();
      final cases = jsonDecode(casesFile.readAsStringSync()) as List;
      expect(cases, isNotEmpty);
      for (final (i, raw) in cases.indexed) {
        final c = raw as Map<String, dynamic>;
        final input = (c['input'] ?? c) as Map<String, dynamic>;
        final expected = (c['expected'] ?? c) as Map<String, dynamic>;
        final wantRisk =
            ((expected['risk'] ?? expected['expected_risk']) as num).toDouble();
        final wantLevel =
            (expected['level'] ?? expected['expected_level']) as String;

        final got = model.predict(WasteRiskInput.fromJson(input));
        expect(
          got.risk,
          closeTo(wantRisk, 0.01),
          reason: 'case $i risk: $input',
        );
        expect(got.level.name, wantLevel, reason: 'case $i level: $input');
      }
    },
    skip: casesFile.existsSync()
        ? false
        : 'No $testCasesPath yet: add test_cases.json from Person 1',
  );
}
