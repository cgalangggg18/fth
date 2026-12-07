enum OpexCategory {
  inputs,
  feedAndSupplies,
  equipmentAndFuel,
}

extension OpexCategoryExtension on OpexCategory {
  String get displayName {
    switch (this) {
      case OpexCategory.inputs:
        return 'Inputs';
      case OpexCategory.feedAndSupplies:
        return 'Feed & Supplies';
      case OpexCategory.equipmentAndFuel:
        return 'Equipment & Fuel';
    }
  }

  List<String> get presetItems {
    switch (this) {
      case OpexCategory.inputs:
        return [
          'Seeds',
          'Plants',
          'Fertilizers',
          'Lime',
          'Herbicides',
          'Pesticides',
        ];
      case OpexCategory.feedAndSupplies:
        return [
          'Purchased livestock feed',
          'Veterinary/medicine costs',
          'Small tools',
          'General farm supplies',
        ];
      case OpexCategory.equipmentAndFuel:
        return [
          'Gasoline',
          'Diesel and Oil (for farm use)',
          'Repairs and maintenance for machinery',
          'Custom hire fees (contract labor/machine work)',
        ];
    }
  }
}

class OpexItem {
  final String id;
  final int? farmId;
  final String? cropId;
  final OpexCategory category;
  final String itemName;
  double amount;
  DateTime date;
  String notes;

  OpexItem({
    required this.id,
    this.farmId,
    this.cropId,
    required this.category,
    required this.itemName,
    required this.amount,
    required this.date,
    this.notes = '',
  });

  factory OpexItem.fromJson(Map<String, dynamic> json) {
    String pId = (json['id'] ?? json['opex_id'] ?? DateTime.now().millisecondsSinceEpoch).toString();
    int? pFarmId;
    if (json['farm_id'] != null || json['farm'] != null) {
      pFarmId = int.tryParse((json['farm_id'] ?? json['farm']).toString());
    }

    String catStr = (json['category'] ?? '').toString().toLowerCase();
    OpexCategory pCategory = OpexCategory.inputs;
    if (catStr.contains('feed') || catStr.contains('supplies')) {
      pCategory = OpexCategory.feedAndSupplies;
    } else if (catStr.contains('equipment') || catStr.contains('fuel')) {
      pCategory = OpexCategory.equipmentAndFuel;
    }

    double pAmount = double.tryParse((json['amount'] ?? json['cost'] ?? json['price'] ?? '0').toString()) ?? 0.0;
    DateTime pDate = json['date'] != null ? (DateTime.tryParse(json['date'].toString()) ?? DateTime.now()) : DateTime.now();

    return OpexItem(
      id: pId,
      farmId: pFarmId,
      cropId: json['crop_id']?.toString() ?? json['crop']?.toString(),
      category: pCategory,
      itemName: (json['item_name'] ?? json['name'] ?? json['title'] ?? 'Farm Expense').toString(),
      amount: pAmount,
      date: pDate,
      notes: (json['notes'] ?? json['description'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'farm_id': farmId,
      'crop_id': cropId,
      'category': category.displayName,
      'item_name': itemName,
      'amount': amount,
      'date': date.toIso8601String().split('T').first,
      'notes': notes,
    };
  }
}
