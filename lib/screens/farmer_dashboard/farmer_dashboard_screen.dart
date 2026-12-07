import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/farmer_registration_provider.dart';
import '../../services/auth_service.dart';
import '../../services/crop_service.dart';
import '../../widgets/notification_bell_button.dart';
import '../../widgets/big_action_button.dart';
import '../../widgets/icon_label_tile.dart';
import '../../utils/crop_icons.dart';
import '../authentication_screen.dart';
import '../../services/farm_service.dart';
import 'farmer_profile_tab.dart';
import 'farm_form_sheet.dart';
import '../notifications_screen.dart';
import 'opex_screen.dart';

class CropItem {
  String id;
  String? cropId;
  String? listingId;
  int? farmId;
  String name;
  String batchNumber;
  int stockQuantity;
  String unit;
  double price;
  double stockPercentage; // 0.0 to 1.0
  IconData icon;
  Color color;

  // Crop Calendar Fields
  DateTime plantingDate;
  DateTime harvestDate;
  String harvestPeriod; // "Early Month", "Mid Month", "Late Month", "Full Month"
  String growthStage; // e.g. Land Prep, Seedling, Vegetative, Flowering, Ready for Harvest

  // OPEX (Operational Expenses) Fields
  double seedsCost;
  double fertilizerCost;
  double laborCost;
  double irrigationMiscCost;

  CropItem({
    required this.id,
    this.cropId,
    this.listingId,
    this.farmId,
    required this.name,
    required this.batchNumber,
    required this.stockQuantity,
    required this.unit,
    required this.price,
    required this.stockPercentage,
    required this.icon,
    required this.color,
    DateTime? plantingDate,
    DateTime? harvestDate,
    this.harvestPeriod = 'Mid Month',
    this.growthStage = 'Vegetative',
    this.seedsCost = 0.0,
    this.fertilizerCost = 0.0,
    this.laborCost = 0.0,
    this.irrigationMiscCost = 0.0,
  })  : plantingDate = plantingDate ?? DateTime.now(),
        harvestDate = harvestDate ?? DateTime.now().add(const Duration(days: 60));

  // --- OPEX FORMULA CALCULATIONS ---
  double get totalOpex => seedsCost + fertilizerCost + laborCost + irrigationMiscCost;
  double get grossRevenue => stockQuantity * price;
  double get netProfit => grossRevenue - totalOpex;
  double get profitMarginPercentage => grossRevenue > 0 ? (netProfit / grossRevenue) * 100 : 0.0;

  // --- CROP CALENDAR CALCULATIONS ---
  int get daysUntilHarvest {
    final diff = harvestDate.difference(DateTime.now()).inDays;
    return diff < 0 ? 0 : diff;
  }

  int get totalDurationDays {
    final days = harvestDate.difference(plantingDate).inDays;
    return days <= 0 ? 1 : days;
  }

  double get calendarProgress {
    final elapsed = DateTime.now().difference(plantingDate).inDays;
    if (elapsed <= 0) return 0.05;
    final total = totalDurationDays;
    if (elapsed >= total) return 1.0;
    return elapsed / total;
  }
}

class FarmerDashboardScreen extends StatefulWidget {
  const FarmerDashboardScreen({super.key});

  @override
  State<FarmerDashboardScreen> createState() => _FarmerDashboardScreenState();
}

class _FarmerDashboardScreenState extends State<FarmerDashboardScreen> {
  int _currentIndex = 0;
  int _cropsSubTab = 0; // 0: Inventory & OPEX, 1: Crop Calendar

  final Color _primaryGreen = const Color(0xFF4CAF50);
  final Color _darkGreen = const Color(0xFF2E7D32);
  final Color _lightGreenBg = const Color(0xFFE8F5E9);

  // Dynamic Crop List - Persisted with CropService & Database
  final List<CropItem> _crops = [];

  Map<String, dynamic>? _userMap;

  List<CropItem> get _filteredCrops {
    final selectedFarmId = FarmService.instance.selectedFarmId;
    if (selectedFarmId == null) return _crops;
    return _crops.where((crop) => crop.farmId == selectedFarmId).toList();
  }

  @override
  void initState() {
    super.initState();
    _loadDataFromBackend();
  }

  Future<void> _loadDataFromBackend() async {
    final userMap = await AuthService().fetchFarmerProfileAndFarm();
    if (userMap != null && mounted) {
      setState(() {
        _userMap = userMap;
      });
    }
    _loadCropsFromDatabase();
  }

  Future<void> _loadCropsFromDatabase() async {
    final loaded = await CropService.loadCrops();
    if (mounted) {
      setState(() {
        final existingMap = {for (var item in _crops) item.id: item};
        final existingNameMap = {for (var item in _crops) item.name.toLowerCase(): item};

        _crops.clear();
        for (var c in loaded) {
          final existing = existingMap[c.id] ?? existingNameMap[c.name.toLowerCase()];

          double seeds = c.seedsCost > 0 ? c.seedsCost : (existing?.seedsCost ?? 0.0);
          double fert = c.fertilizerCost > 0 ? c.fertilizerCost : (existing?.fertilizerCost ?? 0.0);
          double labor = c.laborCost > 0 ? c.laborCost : (existing?.laborCost ?? 0.0);
          double irri = c.irrigationMiscCost > 0 ? c.irrigationMiscCost : (existing?.irrigationMiscCost ?? 0.0);

          _crops.add(CropItem(
            id: c.id,
            cropId: c.cropId,
            listingId: c.listingId,
            farmId: c.farmId,
            name: c.name,
            batchNumber: c.batchNumber,
            stockQuantity: c.stockQuantity,
            unit: c.unit,
            price: c.price,
            stockPercentage: 0.85,
            icon: _getCropIcon(c.name),
            color: _getCropColor(c.name),
            plantingDate: c.plantingDate,
            harvestDate: c.harvestDate,
            harvestPeriod: c.harvestPeriod,
            growthStage: c.growthStage,
            seedsCost: seeds,
            fertilizerCost: fert,
            laborCost: labor,
            irrigationMiscCost: irri,
          ));
        }
      });
    }
  }

  IconData _getCropIcon(String name) {
    return CropIcons.cropIconFor(name).icon;
  }

  Color _getCropColor(String name) {
    return CropIcons.cropIconFor(name).color;
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  String _formatMonthYear(DateTime date) {
    final List<String> monthAbbrs = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${monthAbbrs[date.month - 1]} ${date.year}';
  }

  Future<({DateTime date, String period})?> _showEstimatedHarvestPicker({
    required BuildContext context,
    required DateTime initialDate,
    required DateTime plantingDate,
    String initialPeriod = 'Mid Month',
  }) async {
    int selectedYear = initialDate.year;
    int selectedMonth = initialDate.month;
    String selectedPeriod = initialPeriod;

    final minYear = plantingDate.year;
    final minMonth = plantingDate.month;

    final List<String> monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];

    return showDialog<({DateTime date, String period})>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            bool isMonthValid(int yr, int mth) {
              if (yr < minYear) return false;
              if (yr == minYear && mth < minMonth) return false;
              return true;
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Row(
                children: [
                  Icon(Icons.event, color: Colors.orange, size: 24),
                  SizedBox(width: 8),
                  Text('Estimated Harvest Period', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('SELECT YEAR & MONTH', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: selectedYear,
                            decoration: InputDecoration(
                              labelText: 'Year',
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            items: List.generate(6, (index) => minYear + index).map((yr) {
                              return DropdownMenuItem(value: yr, child: Text(yr.toString()));
                            }).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() {
                                  selectedYear = val;
                                  if (!isMonthValid(selectedYear, selectedMonth)) {
                                    selectedMonth = minMonth;
                                  }
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: selectedMonth,
                            decoration: InputDecoration(
                              labelText: 'Month',
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            items: List.generate(12, (index) => index + 1).map((mth) {
                              final isValid = isMonthValid(selectedYear, mth);
                              return DropdownMenuItem(
                                value: mth,
                                enabled: isValid,
                                child: Text(
                                  monthNames[mth - 1],
                                  style: TextStyle(color: isValid ? Colors.black87 : Colors.grey.shade400),
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null && isMonthValid(selectedYear, val)) {
                                setDialogState(() => selectedMonth = val);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('HARVEST TIMING PERIOD', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: ['Early Month', 'Mid Month', 'Late Month', 'Full Month'].map((period) {
                        final isSelected = selectedPeriod == period;
                        return ChoiceChip(
                          label: Text(period, style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : Colors.black87, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                          selected: isSelected,
                          selectedColor: Colors.orange,
                          backgroundColor: Colors.grey.shade100,
                          onSelected: (sel) {
                            if (sel) setDialogState(() => selectedPeriod = period);
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, null),
                  child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    int day = 15;
                    if (selectedPeriod == 'Early Month') day = 5;
                    if (selectedPeriod == 'Late Month') day = 25;
                    final targetDate = DateTime(selectedYear, selectedMonth, day);
                    Navigator.pop(ctx, (date: targetDate, period: selectedPeriod));
                  },
                  child: const Text('Confirm Period', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAddNewCropModal({CropItem? existingCrop}) {
    CropService.fetchCropTypes(); // Fetch crop options from GET /api/farmers/crop-types/
    
    final isEditing = existingCrop != null;
    final nameController = TextEditingController(text: existingCrop?.name ?? '');
    final batchController = TextEditingController(
      text: existingCrop?.batchNumber ?? 'Batch #${Random().nextInt(900) + 100}',
    );
    final stockController = TextEditingController(
      text: existingCrop != null ? existingCrop.stockQuantity.toString() : '',
    );
    final priceController = TextEditingController(
      text: existingCrop != null ? existingCrop.price.toStringAsFixed(2) : '',
    );
    
    // OPEX Controllers
    final seedsCostController = TextEditingController(
      text: existingCrop != null && existingCrop.seedsCost > 0 ? existingCrop.seedsCost.toStringAsFixed(0) : '',
    );
    final fertilizerCostController = TextEditingController(
      text: existingCrop != null && existingCrop.fertilizerCost > 0 ? existingCrop.fertilizerCost.toStringAsFixed(0) : '',
    );
    final laborCostController = TextEditingController(
      text: existingCrop != null && existingCrop.laborCost > 0 ? existingCrop.laborCost.toStringAsFixed(0) : '',
    );
    final irrigationCostController = TextEditingController(
      text: existingCrop != null && existingCrop.irrigationMiscCost > 0 ? existingCrop.irrigationMiscCost.toStringAsFixed(0) : '',
    );

    bool isSubmittingCrop = false;
    String? errorMessage;
    String selectedUnit = existingCrop?.unit ?? 'kg';
    String selectedGrowthStage = existingCrop?.growthStage ?? 'Vegetative Growth';
    
    final now = DateTime.now();
    final firstAllowedPlantingDate = DateTime(now.year, now.month, 1);
    
    DateTime plantingDate = existingCrop?.plantingDate ?? now;
    DateTime harvestDate = existingCrop?.harvestDate ?? DateTime(now.year, now.month + 2, 15);
    String harvestPeriod = existingCrop?.harvestPeriod ?? 'Mid Month';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            // Live OPEX Calculation inside modal
            double seeds = double.tryParse(seedsCostController.text) ?? 0.0;
            double fert = double.tryParse(fertilizerCostController.text) ?? 0.0;
            double labor = double.tryParse(laborCostController.text) ?? 0.0;
            double irri = double.tryParse(irrigationCostController.text) ?? 0.0;
            double totalOpex = seeds + fert + labor + irri;

            int qty = int.tryParse(stockController.text) ?? 0;
            double prc = double.tryParse(priceController.text) ?? 0.0;
            double expectedRevenue = qty * prc;
            double estimatedProfit = expectedRevenue - totalOpex;

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                top: 24,
                left: 24,
                right: 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isEditing ? 'Edit Crop & OPEX Details' : 'Add Crop & OPEX Formula',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Autocomplete<String>(
                      optionsBuilder: (TextEditingValue textEditingValue) {
                        final options = CropService.cropTypes;
                        if (textEditingValue.text.isEmpty) {
                          return options;
                        }
                        return options.where((String option) {
                          return option.toLowerCase().contains(textEditingValue.text.toLowerCase());
                        });
                      },
                      onSelected: (String selection) {
                        nameController.text = selection;
                      },
                      fieldViewBuilder: (context, textController, focusNode, onFieldSubmitted) {
                        // Keep nameController synced
                        textController.addListener(() {
                          nameController.text = textController.text;
                        });
                        return TextField(
                          controller: textController,
                          focusNode: focusNode,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: 'Crop Name / Type',
                            hintText: 'Select or type e.g. Red Onions, Rice, Tomatoes',
                            prefixIcon: const Icon(Icons.eco, color: Color(0xFF4CAF50)),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: stockController,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setModalState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Stock Quantity',
                              hintText: 'e.g. 500',
                              prefixIcon: const Icon(Icons.inventory_2_outlined, color: Color(0xFF4CAF50)),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        DropdownButton<String>(
                          value: selectedUnit,
                          items: const [
                            DropdownMenuItem(value: 'kg', child: Text('kg')),
                            DropdownMenuItem(value: 'units', child: Text('units')),
                            DropdownMenuItem(value: 'sacks', child: Text('sacks')),
                            DropdownMenuItem(value: 'crates', child: Text('crates')),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setModalState(() => selectedUnit = val);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setModalState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Price per Unit (₱)',
                        hintText: 'e.g. 75.00',
                        prefixIcon: const Icon(Icons.payments_outlined, color: Color(0xFF4CAF50)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // SECTION: CROP CALENDAR
                    const Text(
                      'CROP CALENDAR DATES',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87, letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: plantingDate.isBefore(firstAllowedPlantingDate) ? firstAllowedPlantingDate : plantingDate,
                                firstDate: firstAllowedPlantingDate,
                                lastDate: DateTime(now.year + 5),
                              );
                              if (picked != null) {
                                setModalState(() {
                                  plantingDate = picked;
                                  if (harvestDate.year < plantingDate.year || (harvestDate.year == plantingDate.year && harvestDate.month < plantingDate.month)) {
                                    harvestDate = DateTime(plantingDate.year, plantingDate.month + 2, 15);
                                  }
                                });
                              }
                            },
                            icon: const Icon(Icons.calendar_today, size: 16, color: Color(0xFF4CAF50)),
                            label: Text('Plant: ${_formatDate(plantingDate)}', style: const TextStyle(fontSize: 11)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final res = await _showEstimatedHarvestPicker(
                                context: context,
                                initialDate: harvestDate,
                                plantingDate: plantingDate,
                                initialPeriod: harvestPeriod,
                              );
                              if (res != null) {
                                setModalState(() {
                                  harvestDate = res.date;
                                  harvestPeriod = res.period;
                                });
                              }
                            },
                            icon: const Icon(Icons.event, size: 16, color: Colors.orange),
                            label: Text('Est. Harvest: ${_formatMonthYear(harvestDate)} ($harvestPeriod)', style: const TextStyle(fontSize: 10)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: selectedGrowthStage,
                      decoration: InputDecoration(
                        labelText: 'Growth Stage',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Land Preparation', child: Text('Land Preparation')),
                        DropdownMenuItem(value: 'Seedling / Planting', child: Text('Seedling / Planting')),
                        DropdownMenuItem(value: 'Vegetative Growth', child: Text('Vegetative Growth')),
                        DropdownMenuItem(value: 'Flowering & Grain Filling', child: Text('Flowering & Grain Filling')),
                        DropdownMenuItem(value: 'Ready for Harvest', child: Text('Ready for Harvest')),
                      ],
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedGrowthStage = val);
                      },
                    ),
                    const SizedBox(height: 20),

                    // SECTION: OPEX FORMULA (OPERATIONAL EXPENSES)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _primaryGreen.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.calculate, color: Color(0xFF2E7D32), size: 20),
                              SizedBox(width: 8),
                              Text(
                                'OPEX FORMULA (Operational Expenses)',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF2E7D32)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: seedsCostController,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setModalState(() {}),
                                  decoration: InputDecoration(
                                    labelText: 'Seeds Cost (₱)',
                                    hintText: '0',
                                    isDense: true,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: fertilizerCostController,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setModalState(() {}),
                                  decoration: InputDecoration(
                                    labelText: 'Fertilizer (₱)',
                                    hintText: '0',
                                    isDense: true,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: laborCostController,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setModalState(() {}),
                                  decoration: InputDecoration(
                                    labelText: 'Labor/Machinery (₱)',
                                    hintText: '0',
                                    isDense: true,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: irrigationCostController,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setModalState(() {}),
                                  decoration: InputDecoration(
                                    labelText: 'Irrigation/Misc (₱)',
                                    hintText: '0',
                                    isDense: true,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          // Live Calculation Formula Summary
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Total OPEX: ₱${totalOpex.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                              Text('Expected Rev: ₱${expectedRevenue.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.blue)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Est. Net Profit:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              Text(
                                '₱${estimatedProfit.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: estimatedProfit >= 0 ? _primaryGreen : Colors.red,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    if (errorMessage != null && errorMessage!.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                errorMessage!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    BigActionButton(
                      onPressed: isSubmittingCrop
                          ? null
                          : () async {
                              final cropName = nameController.text.trim();
                              if (cropName.isEmpty) {
                                setModalState(() => errorMessage = 'Crop name is required.');
                                return;
                              }

                              final parsedStock = int.tryParse(stockController.text.trim());
                              if (parsedStock == null || parsedStock <= 0) {
                                setModalState(() => errorMessage = 'Stock quantity (kg) must be a number greater than 0.');
                                return;
                              }

                              final parsedPrice = double.tryParse(priceController.text.trim());
                              if (parsedPrice == null || parsedPrice < 0) {
                                setModalState(() => errorMessage = 'Price per unit must be greater than or equal to 0.');
                                return;
                              }

                              if (plantingDate.isBefore(firstAllowedPlantingDate)) {
                                setModalState(() => errorMessage = 'Planting date cannot be earlier than the 1st day of the current month.');
                                return;
                              }

                              if (harvestDate.year < plantingDate.year || (harvestDate.year == plantingDate.year && harvestDate.month < plantingDate.month)) {
                                setModalState(() => errorMessage = 'Estimated harvest month cannot be earlier than the planting month.');
                                return;
                              }

                              setModalState(() {
                                isSubmittingCrop = true;
                                errorMessage = null;
                              });

                              final selectedCropTypeId = CropService.getCropTypeId(cropName);

                              final cropData = CropData(
                                id: existingCrop?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                                cropId: existingCrop?.cropId,
                                listingId: existingCrop?.listingId,
                                farmId: existingCrop?.farmId ?? FarmService.instance.selectedFarmId,
                                cropTypeId: selectedCropTypeId,
                                name: cropName,
                                batchNumber: batchController.text.trim(),
                                stockQuantity: parsedStock,
                                unit: selectedUnit,
                                price: parsedPrice,
                                plantingDate: plantingDate,
                                harvestDate: harvestDate,
                                harvestPeriod: harvestPeriod,
                                growthStage: selectedGrowthStage,
                                seedsCost: double.tryParse(seedsCostController.text) ?? 0.0,
                                fertilizerCost: double.tryParse(fertilizerCostController.text) ?? 0.0,
                                laborCost: double.tryParse(laborCostController.text) ?? 0.0,
                                irrigationMiscCost: double.tryParse(irrigationCostController.text) ?? 0.0,
                              );

                              final result = isEditing
                                  ? await CropService.updateCrop(cropData)
                                  : await CropService.addCrop(cropData);

                              setModalState(() => isSubmittingCrop = false);

                              if (context.mounted) {
                                final messenger = ScaffoldMessenger.of(context);
                                Navigator.pop(context);

                                if (result.success) {
                                  await _loadCropsFromDatabase();
                                  await FarmService.instance.fetchFarms();
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text('✅ $cropName ${isEditing ? "updated" : "saved"} successfully!'),
                                      backgroundColor: Colors.green,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                } else {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(result.message),
                                      backgroundColor: Colors.red.shade700,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              }
                            },
                      backgroundColor: _primaryGreen,
                      isLoading: isSubmittingCrop,
                      icon: isEditing ? Icons.check_circle_outline : Icons.add_circle,
                      label: isEditing ? 'Save Changes' : 'Save Crop',
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showCropDetailModal(CropItem crop) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: crop.color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                    child: Icon(crop.icon, color: crop.color, size: 32),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(crop.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                        Text(
                          crop.batchNumber.trim().isNotEmpty
                              ? '${crop.batchNumber.trim()} • ${crop.stockQuantity} ${crop.unit} @ ₱${crop.price}/unit'
                              : '${crop.stockQuantity} ${crop.unit} @ ₱${crop.price}/unit',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 32),

              // 1. CROP CALENDAR DETAILS
              const Text('CROP CALENDAR TIMELINE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.grey.shade200)),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Planting Date', style: TextStyle(fontSize: 11, color: Colors.grey)),
                            Text(_formatDate(crop.plantingDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: _lightGreenBg, borderRadius: BorderRadius.circular(8)),
                          child: Text(crop.growthStage, style: TextStyle(color: _darkGreen, fontWeight: FontWeight.bold, fontSize: 11)),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Text('Expected Harvest', style: TextStyle(fontSize: 11, color: Colors.grey)),
                            Text(_formatDate(crop.harvestDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: crop.calendarProgress,
                        minHeight: 10,
                        backgroundColor: Colors.grey.shade300,
                        valueColor: AlwaysStoppedAnimation<Color>(_primaryGreen),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('${crop.daysUntilHarvest} days remaining until harvest', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87)),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // 2. OPEX FORMULA BREAKDOWN
              const Text('OPEX FINANCIAL BREAKDOWN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.green.shade50.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _primaryGreen.withValues(alpha: 0.3)),
                ),
                child: Column(
                  children: [
                    _buildOpexRow('Seeds / Seedlings', crop.seedsCost),
                    _buildOpexRow('Fertilizers & Chemicals', crop.fertilizerCost),
                    _buildOpexRow('Labor & Machinery', crop.laborCost),
                    _buildOpexRow('Irrigation & Utilities', crop.irrigationMiscCost),
                    const Divider(),
                    _buildOpexRow('TOTAL OPEX (A)', crop.totalOpex, isBold: true),
                    _buildOpexRow('Gross Expected Revenue (B)', crop.grossRevenue, isBold: true, color: Colors.blue.shade700),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('ESTIMATED NET PROFIT (B - A)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                              Text('${crop.profitMarginPercentage.toStringAsFixed(1)}% Profit Margin', style: TextStyle(fontSize: 10, color: _darkGreen, fontWeight: FontWeight.bold)),
                            ],
                          ),
                          Text(
                            '₱${crop.netProfit.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: crop.netProfit >= 0 ? _primaryGreen : Colors.red,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOpexRow(String label, double amount, {bool isBold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 12, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
          Text('₱${amount.toStringAsFixed(2)}', style: TextStyle(fontSize: 12, fontWeight: isBold ? FontWeight.bold : FontWeight.w500, color: color)),
        ],
      ),
    );
  }

  Widget _buildCompactFarmChips() {
    return AnimatedBuilder(
      animation: FarmService.instance,
      builder: (context, _) {
        final farmService = FarmService.instance;
        final farms = farmService.farms;
        final selectedFarmId = farmService.selectedFarmId;

        if (farms.length <= 1) return const SizedBox.shrink();

        return Container(
          margin: const EdgeInsets.only(top: 12, bottom: 8),
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: ChoiceChip(
                  label: const Text('All Farms'),
                  selected: selectedFarmId == null,
                  onSelected: (bool selected) {
                    if (selected) {
                      farmService.selectFarm(null);
                      setState(() {});
                    }
                  },
                  selectedColor: _primaryGreen,
                  backgroundColor: Colors.white,
                  labelStyle: TextStyle(
                    color: selectedFarmId == null ? Colors.white : Colors.black87,
                    fontWeight: selectedFarmId == null ? FontWeight.bold : FontWeight.w500,
                    fontSize: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: selectedFarmId == null ? _primaryGreen : Colors.grey.shade300,
                    ),
                  ),
                ),
              ),
              ...farms.map((farm) {
                final isSelected = selectedFarmId == farm.id;
                final farmLabel = farm.name.isNotEmpty ? farm.name : 'Farm #${farm.id}';

                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: ChoiceChip(
                    label: Text(farmLabel),
                    selected: isSelected,
                    onSelected: (bool selected) {
                      if (selected) {
                        farmService.selectFarm(farm);
                      } else {
                        farmService.selectFarm(null);
                      }
                      setState(() {});
                    },
                    selectedColor: _primaryGreen,
                    backgroundColor: Colors.white,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : Colors.black87,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      fontSize: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: isSelected ? _primaryGreen : Colors.grey.shade300,
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final farmerProvider = Provider.of<FarmerRegistrationProvider>(context);
    final userData = AuthService.currentUserData ?? {};

    String farmerName = userData['first_name'] != null || userData['last_name'] != null
        ? '${userData['first_name'] ?? userData['firstname'] ?? ''} ${userData['last_name'] ?? userData['lastname'] ?? ''}'.trim()
        : (userData['full_name'] ?? userData['name'] ?? userData['username'] ?? farmerProvider.model.fullName).toString().trim();

    if (farmerName.isEmpty) {
      farmerName = 'Farmer';
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF9FBF9),
      body: SafeArea(
        child: IndexedStack(
          index: _currentIndex,
          children: [
            _buildHomeTab(farmerName),
            _buildCropsTab(),
            _buildSalesTab(),
            FarmerProfileTab(
              initialUser: userData.isNotEmpty ? userData : _userMap,
              onFarmsChanged: () {
                _loadDataFromBackend();
              },
              onLogout: () {
                AuthService.isAuthenticated = false;
                AuthService.currentUserData = null;
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (context) => const AuthenticationScreen()),
                  (route) => false,
                );
              },
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddNewCropModal,
        backgroundColor: _primaryGreen,
        elevation: 4,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, size: 30, color: Colors.white),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8.0,
        color: Colors.white,
        elevation: 12,
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(0, Icons.home_rounded, 'HOME'),
              _buildNavItem(1, Icons.eco_rounded, 'CROPS'),
              const SizedBox(width: 48), // Gap for central FloatingActionButton
              _buildNavItem(2, Icons.bar_chart_rounded, 'SALES'),
              _buildNavItem(3, Icons.person_rounded, 'PROFILE'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    bool isSelected = _currentIndex == index;
    return InkWell(
      onTap: () => setState(() => _currentIndex = index),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: isSelected ? _primaryGreen : Colors.grey.shade400,
              size: 24,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? _primaryGreen : Colors.grey.shade400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- TAB 1: HOME DASHBOARD ---
  Widget _buildHomeTab(String farmerName) {
    final activeCrops = _filteredCrops;
    double totalNetProfit = activeCrops.fold(0.0, (sum, item) => sum + item.netProfit);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. TOP HEADER BAR
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: _primaryGreen.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(color: _primaryGreen, width: 2),
                ),
                child: const ClipOval(
                  child: Icon(Icons.person, color: Color(0xFF2E7D32), size: 32),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hello, $farmerName!',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: _lightGreenBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'PREMIUM FARMER',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _darkGreen, letterSpacing: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const NotificationBellButton(),
            ],
          ),
          _buildCompactFarmChips(),
          const SizedBox(height: 20),

          // 2. METRIC SUMMARY CARDS WITH OPEX
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const OpexScreen()),
                    );
                  },
                  child: _buildMetricCard(
                    title: 'EST. NET PROFIT',
                    value: '₱${totalNetProfit.toStringAsFixed(0)}',
                    badgeText: 'Manage OPEX →',
                    badgeColor: _primaryGreen,
                    badgeBg: _lightGreenBg,
                    valueColor: _primaryGreen,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _buildMetricCard(
                  title: 'ACTIVE CROPS',
                  value: '${activeCrops.length}',
                  badgeText: '${activeCrops.length} in calendar',
                  badgeColor: Colors.orange.shade800,
                  badgeBg: Colors.orange.shade50,
                  valueColor: Colors.deepOrange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 3. QUICK SHORTCUTS STRIP
          const Text(
            'QUICK SHORTCUTS',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                SizedBox(
                  width: 86,
                  child: IconLabelTile(
                    label: 'Add Crop',
                    icon: Icons.add_circle_outline,
                    onTap: () => _showAddNewCropModal(),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 86,
                  child: IconLabelTile(
                    label: 'Add Farm',
                    icon: Icons.landscape_outlined,
                    onTap: () async {
                      final added = await showFarmFormSheet(context: context);
                      if (added && mounted) _loadDataFromBackend();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 86,
                  child: IconLabelTile(
                    label: 'OPEX',
                    icon: Icons.calculate_outlined,
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => const OpexScreen()),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 86,
                  child: IconLabelTile(
                    label: 'Harvest',
                    icon: Icons.event_available_outlined,
                    onTap: () => setState(() {
                      _currentIndex = 1;
                      _cropsSubTab = 1;
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 86,
                  child: IconLabelTile(
                    label: 'Alerts',
                    icon: Icons.notifications_none_rounded,
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => const NotificationsScreen()),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 4. MY CROPS SECTION
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'My Crops',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87),
              ),
              TextButton.icon(
                onPressed: _showAddNewCropModal,
                icon: Icon(Icons.add_circle, color: _primaryGreen, size: 18),
                label: Text(
                  'ADD NEW',
                  style: TextStyle(color: _primaryGreen, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          activeCrops.isEmpty
              ? _buildEmptyCropsState()
              : ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: activeCrops.length,
                  itemBuilder: (context, index) {
                    final crop = activeCrops[index];
                    return _buildCropCard(crop);
                  },
                ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  // --- EMPTY CROPS STATE CARD ---
  Widget _buildEmptyCropsState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _lightGreenBg,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.eco_rounded, size: 40, color: _primaryGreen),
          ),
          const SizedBox(height: 16),
          const Text(
            'No Crops Listed Yet',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
          ),
          const SizedBox(height: 8),
          const Text(
            'Start adding your harvested crops with Crop Calendar & OPEX formulas to manage your inventory and profitability.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _showAddNewCropModal,
            icon: const Icon(Icons.add, size: 20, color: Colors.white),
            label: const Text('Add Your First Crop', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryGreen,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 2: CROPS TAB (WITH CROP CALENDAR & OPEX FORMULA) ---
  Widget _buildCropsTab() {
    final activeCrops = _filteredCrops;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Crop Inventory', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              ElevatedButton.icon(
                onPressed: _showAddNewCropModal,
                icon: const Icon(Icons.add, size: 18, color: Colors.white),
                label: const Text('Add Crop', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: _primaryGreen),
              ),
            ],
          ),
          _buildCompactFarmChips(),
          const SizedBox(height: 16),

          // SUB-NAVIGATION TAB: Inventory/OPEX vs Crop Calendar
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _cropsSubTab = 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _cropsSubTab == 0 ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: _cropsSubTab == 0 ? [const BoxShadow(color: Colors.black12, blurRadius: 4)] : [],
                      ),
                      child: Center(
                        child: Text(
                          'Inventory & OPEX',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _cropsSubTab == 0 ? _primaryGreen : Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _cropsSubTab = 1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _cropsSubTab == 1 ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: _cropsSubTab == 1 ? [const BoxShadow(color: Colors.black12, blurRadius: 4)] : [],
                      ),
                      child: Center(
                        child: Text(
                          'Crop Calendar',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _cropsSubTab == 1 ? _primaryGreen : Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          activeCrops.isEmpty
              ? _buildEmptyCropsState()
              : _cropsSubTab == 0
                  ? ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: activeCrops.length,
                      itemBuilder: (context, index) => _buildCropCard(activeCrops[index]),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: activeCrops.length,
                      itemBuilder: (context, index) => _buildCropCalendarCard(activeCrops[index]),
                    ),
        ],
      ),
    );
  }

  // --- CROP CALENDAR VIEW CARD ---
  Widget _buildCropCalendarCard(CropItem crop) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(crop.icon, color: crop.color, size: 24),
              const SizedBox(width: 8),
              Text(crop.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: _lightGreenBg, borderRadius: BorderRadius.circular(8)),
                child: Text(crop.growthStage, style: TextStyle(color: _darkGreen, fontWeight: FontWeight.bold, fontSize: 10)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Planted: ${_formatDate(crop.plantingDate)}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
              Text('Harvest: ${_formatDate(crop.harvestDate)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.orange)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: crop.calendarProgress,
              minHeight: 8,
              backgroundColor: Colors.grey.shade200,
              valueColor: AlwaysStoppedAnimation<Color>(_primaryGreen),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${crop.daysUntilHarvest} days to harvest', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black87)),
              GestureDetector(
                onTap: () => _showCropDetailModal(crop),
                child: Text('View OPEX Details →', style: TextStyle(fontSize: 11, color: _primaryGreen, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --- TAB 3: SALES TAB ---
  Widget _buildSalesTab() {
    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Sales & Orders', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10)],
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _lightGreenBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.shopping_bag_outlined, size: 36, color: _primaryGreen),
                ),
                const SizedBox(height: 16),
                const Text(
                  'No Active Orders Yet',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Orders placed by buyers will automatically appear here once your crops are listed.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- METRIC CARD BUILDER ---
  Widget _buildMetricCard({
    required String title,
    required String value,
    required String badgeText,
    required Color badgeColor,
    required Color badgeBg,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: valueColor),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              badgeText,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor),
            ),
          ),
        ],
      ),
    );
  }

  // --- CROP CARD BUILDER ---
  Widget _buildCropCard(CropItem crop) {
    return GestureDetector(
      onTap: () => _showCropDetailModal(crop),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                // Crop Avatar Icon Container
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: crop.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(
                    child: Icon(crop.icon, color: crop.color, size: 28),
                  ),
                ),
                const SizedBox(width: 14),
                // Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              crop.name,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black87),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: _lightGreenBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              crop.farmId != null ? 'Farm #${crop.farmId}' : 'Linked Farm',
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: _darkGreen),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        crop.batchNumber.trim().isNotEmpty
                            ? '${crop.batchNumber.trim()} • ${crop.stockQuantity} ${crop.unit} in stock'
                            : '${crop.stockQuantity} ${crop.unit} in stock',
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Harvest in ${crop.daysUntilHarvest} days (${crop.growthStage})',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.orange.shade800),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Price and Edit/Delete Options
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '₱${crop.price.toStringAsFixed(2)}',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _primaryGreen),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _showAddNewCropModal(existingCrop: crop),
                          child: const Icon(Icons.edit_outlined, size: 18, color: Colors.blueAccent),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () {
                            showDialog(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                title: const Text('Delete Crop Listing?', style: TextStyle(fontWeight: FontWeight.bold)),
                                content: Text('Are you sure you want to delete ${crop.name} from your listing and farm inventory?'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                                  ),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.redAccent,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    onPressed: () async {
                                      Navigator.pop(ctx);
                                      final messenger = ScaffoldMessenger.of(context);

                                      final result = await CropService.deleteCrop(
                                        crop.id,
                                        cropId: crop.cropId,
                                        listingId: crop.listingId,
                                      );

                                      if (result.success) {
                                        await _loadCropsFromDatabase();
                                        await FarmService.instance.fetchFarms();
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text('✅ ${crop.name} deleted successfully.'),
                                            backgroundColor: Colors.green,
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      } else {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text('❌ Failed to delete ${crop.name}: ${result.message}'),
                                            backgroundColor: Colors.red.shade700,
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      }
                                    },
                                    child: const Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            );
                          },
                          child: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                        ),
                      ],
                    ),
                    Text(
                      'per ${crop.unit}',
                      style: const TextStyle(fontSize: 10, color: Colors.grey),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            // OPEX & Profit Summary Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.green.shade50.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('OPEX: ₱${crop.totalOpex.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.black87)),
                  Text(
                    'Net Profit: ₱${crop.netProfit.toStringAsFixed(0)} (${crop.profitMarginPercentage.toStringAsFixed(0)}%)',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: crop.netProfit >= 0 ? _darkGreen : Colors.red),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- CUSTOM PAINTER FOR EARNINGS PERFORMANCE GRAPH ---
class PerformanceChartPainter extends CustomPainter {
  final Color color;
  PerformanceChartPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final Paint linePaint = Paint()
      ..color = color
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final Paint fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.35),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final Path path = Path();
    final double width = size.width;
    final double height = size.height;

    // Define curve control points matching the reference image curve
    final List<Offset> points = [
      Offset(0, height * 0.65),
      Offset(width * 0.16, height * 0.40),
      Offset(width * 0.33, height * 0.55),
      Offset(width * 0.50, height * 0.20),
      Offset(width * 0.66, height * 0.48),
      Offset(width * 0.83, height * 0.10),
      Offset(width, height * 0.25),
    ];

    path.moveTo(points[0].dx, points[0].dy);

    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final controlPoint1 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p0.dy);
      final controlPoint2 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p1.dy);
      path.cubicTo(controlPoint1.dx, controlPoint1.dy, controlPoint2.dx, controlPoint2.dy, p1.dx, p1.dy);
    }

    final Path fillPath = Path.from(path)
      ..lineTo(width, height)
      ..lineTo(0, height)
      ..close();

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, linePaint);

    // Draw active data point dot
    final Paint dotPaint = Paint()..color = color;
    final Paint whiteDotPaint = Paint()..color = Colors.white;
    canvas.drawCircle(points[5], 6, dotPaint);
    canvas.drawCircle(points[5], 3, whiteDotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
