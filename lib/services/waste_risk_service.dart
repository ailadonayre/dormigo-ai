import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../models/pantry_item.dart';

/// Waste-risk model, implemented against `waste-risk-contract.md`.
///
/// Input: one pantry item described by six fields (see [WasteRiskInput]).
/// Output: [WasteRisk] with `risk` in 0.0–1.0 and a `level`.

/// `past_waste_rate` to use when a user has no history for a category.
const double kColdStartWasteRate = 0.3;

/// `days_until_expiry` to use when an item has no expiry date.
const int kNoExpiryDays = 30;

const String kWasteRiskModelAsset = 'assets/models/waste_risk_model.json';

enum WasteRiskLevel {
  low,
  medium,
  high;

  /// high if risk >= 0.6, medium if 0.3 to < 0.6, low if < 0.3.
  static WasteRiskLevel fromRisk(double risk) {
    if (risk >= 0.6) return WasteRiskLevel.high;
    if (risk >= 0.3) return WasteRiskLevel.medium;
    return WasteRiskLevel.low;
  }
}

class WasteRisk {
  final double risk;
  final WasteRiskLevel level;

  WasteRisk(this.risk) : level = WasteRiskLevel.fromRisk(risk);

  Map<String, dynamic> toJson() => {'risk': risk, 'level': level.name};

  @override
  String toString() => 'WasteRisk(${risk.toStringAsFixed(3)}, ${level.name})';
}

class WasteRiskInput {
  final String category;
  final String storageLocation;
  final int daysUntilExpiry;
  final int daysSinceAdded;
  final double quantity;
  final double pastWasteRate;

  const WasteRiskInput({
    required this.category,
    required this.storageLocation,
    required this.daysUntilExpiry,
    required this.daysSinceAdded,
    required this.quantity,
    required this.pastWasteRate,
  });

  /// Builds the contract input from an app item. [now] is injectable for tests.
  factory WasteRiskInput.fromItem(
    PantryItem item, {
    double pastWasteRate = kColdStartWasteRate,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final added = DateTime(
      item.addedAt.year,
      item.addedAt.month,
      item.addedAt.day,
    );
    final int daysUntilExpiry;
    if (item.expiryDate == null) {
      daysUntilExpiry = kNoExpiryDays;
    } else {
      final exp = item.expiryDate!;
      daysUntilExpiry = DateTime(
        exp.year,
        exp.month,
        exp.day,
      ).difference(today).inDays;
    }
    return WasteRiskInput(
      category: item.category.name,
      storageLocation: item.storageLocation.name,
      daysUntilExpiry: daysUntilExpiry,
      daysSinceAdded: math.max(0, today.difference(added).inDays),
      quantity: item.quantity,
      pastWasteRate: pastWasteRate.clamp(0.0, 1.0).toDouble(),
    );
  }

  factory WasteRiskInput.fromJson(Map<String, dynamic> json) => WasteRiskInput(
    category: json['category'] as String,
    storageLocation: json['storage_location'] as String,
    daysUntilExpiry: (json['days_until_expiry'] as num).round(),
    daysSinceAdded: (json['days_since_added'] as num).round(),
    quantity: (json['quantity'] as num).toDouble(),
    pastWasteRate: (json['past_waste_rate'] as num).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'category': category,
    'storage_location': storageLocation,
    'days_until_expiry': daysUntilExpiry,
    'days_since_added': daysSinceAdded,
    'quantity': quantity,
    'past_waste_rate': pastWasteRate,
  };
}

/// Logistic regression: risk = sigmoid(intercept + Σ weight·feature
///   + category[category] + storage_location[storage_location]).
///
/// Expected JSON:
/// ```json
/// {
///   "type": "logistic_regression",
///   "intercept": -1.0,
///   "weights": {"days_until_expiry": -0.12, "days_since_added": 0.05,
///               "quantity": 0.05, "past_waste_rate": 3.0},
///   "category": {"vegetables": 0.6, ...},
///   "storage_location": {"shelf": 0.0, ...}
/// }
/// ```
/// One-hot levels missing from the maps contribute 0 (the reference level).
class WasteRiskModel {
  final double intercept;
  final Map<String, double> weights;
  final Map<String, double> category;
  final Map<String, double> storageLocation;

  const WasteRiskModel({
    required this.intercept,
    required this.weights,
    this.category = const {},
    this.storageLocation = const {},
  });

  static const numericFeatures = [
    'days_until_expiry',
    'days_since_added',
    'quantity',
    'past_waste_rate',
  ];

  factory WasteRiskModel.fromJson(Map<String, dynamic> json) {
    final type = json['type'] ?? 'logistic_regression';
    if (type != 'logistic_regression') {
      throw FormatException('Unsupported waste-risk model type: $type');
    }
    Map<String, double> nums(Object? raw) => {
      for (final e in ((raw as Map?) ?? const {}).entries)
        e.key as String: (e.value as num).toDouble(),
    };
    return WasteRiskModel(
      intercept: (json['intercept'] as num).toDouble(),
      weights: nums(json['weights']),
      category: nums(json['category']),
      storageLocation: nums(json['storage_location']),
    );
  }

  WasteRisk predict(WasteRiskInput input) {
    final features = <String, double>{
      'days_until_expiry': input.daysUntilExpiry.toDouble(),
      'days_since_added': input.daysSinceAdded.toDouble(),
      'quantity': input.quantity,
      'past_waste_rate': input.pastWasteRate,
    };
    var z = intercept;
    for (final f in numericFeatures) {
      z += (weights[f] ?? 0) * features[f]!;
    }
    z += category[input.category] ?? 0;
    z += storageLocation[input.storageLocation] ?? 0;
    return WasteRisk(1 / (1 + math.exp(-z)));
  }
}

class WasteRiskService {
  WasteRiskService._();
  static final WasteRiskService instance = WasteRiskService._();

  WasteRiskModel? _model;

  bool get isReady => _model != null;

  @visibleForTesting
  set model(WasteRiskModel? m) => _model = m;

  /// Loads model weights from the bundled asset. On failure the service stays
  /// unready and [predict] returns null, so the UI simply shows no risk badge.
  Future<void> loadFromAsset([String path = kWasteRiskModelAsset]) async {
    try {
      final raw = await rootBundle.loadString(path);
      _model = WasteRiskModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Waste-risk model failed to load from $path: $e');
    }
  }

  WasteRisk? predict(
    PantryItem item, {
    double pastWasteRate = kColdStartWasteRate,
    DateTime? now,
  }) {
    final m = _model;
    if (m == null) return null;
    return m.predict(
      WasteRiskInput.fromItem(item, pastWasteRate: pastWasteRate, now: now),
    );
  }
}
