import 'package:flutter/material.dart';
import '../../models/opex_item.dart';
import '../../services/crop_service.dart';
import '../../services/farm_service.dart';
import '../../services/opex_service.dart';

class OpexScreen extends StatefulWidget {
  const OpexScreen({super.key});

  @override
  State<OpexScreen> createState() => _OpexScreenState();
}

class _OpexScreenState extends State<OpexScreen> {
  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);
  static const Color _lightGreenBg = Color(0xFFE8F5E9);

  final _opexService = OpexService();

  @override
  void initState() {
    super.initState();
    _opexService.fetchOpexItems();
  }

  String _formatCurrency(double val) {
    return '₱${val.toStringAsFixed(2)}';
  }

  String _formatDate(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  double _calculateGrossRevenue(int? selectedFarmId) {
    final crops = CropService.savedCrops;
    final filtered = selectedFarmId == null
        ? crops
        : crops.where((c) => c.farmId == null || c.farmId == selectedFarmId).toList();

    double revenue = 0.0;
    for (var crop in filtered) {
      if (crop.grossRevenue > 0) {
        revenue += crop.grossRevenue;
      } else if (crop.stockQuantity > 0) {
        // Fallback default price estimate if price is unset/unmapped
        double estimatedPrice = crop.price > 0 ? crop.price : 45.00;
        revenue += crop.stockQuantity * estimatedPrice;
      }
    }

    // Default market estimate if no crops are listed yet
    if (revenue == 0.0 && filtered.isEmpty) {
      revenue = 25000.00;
    }
    return revenue;
  }

  void _showAddEditOpexSheet({OpexItem? existingItem, OpexCategory? defaultCategory}) {
    final isEditing = existingItem != null;
    OpexCategory selectedCategory = existingItem?.category ?? defaultCategory ?? OpexCategory.inputs;
    
    final itemNameController = TextEditingController(text: existingItem?.itemName ?? '');
    final amountController = TextEditingController(
      text: existingItem != null ? existingItem.amount.toStringAsFixed(2) : '',
    );
    final notesController = TextEditingController(text: existingItem?.notes ?? '');
    DateTime selectedDate = existingItem?.date ?? DateTime.now();

    String? errorMessage;
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (innerCtx, setSheetState) {
            final presets = selectedCategory.presetItems;

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(innerCtx).viewInsets.bottom + 24,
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
                          isEditing ? 'Edit Expense Item' : 'Add Expense Item',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // CATEGORY SELECTOR
                    DropdownButtonFormField<OpexCategory>(
                      initialValue: selectedCategory,
                      decoration: InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: OpexCategory.values.map((cat) {
                        return DropdownMenuItem(
                          value: cat,
                          child: Text(cat.displayName),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setSheetState(() {
                            selectedCategory = val;
                            itemNameController.clear();
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),

                    // ITEM NAME WITH PRESET SUGGESTIONS
                    Autocomplete<String>(
                      initialValue: TextEditingValue(text: itemNameController.text),
                      optionsBuilder: (TextEditingValue textVal) {
                        if (textVal.text.isEmpty) return presets;
                        return presets.where((p) => p.toLowerCase().contains(textVal.text.toLowerCase()));
                      },
                      onSelected: (val) => itemNameController.text = val,
                      fieldViewBuilder: (ctx, textCtrl, focusNode, onSubmitted) {
                        textCtrl.addListener(() {
                          itemNameController.text = textCtrl.text;
                        });
                        return TextField(
                          controller: textCtrl,
                          focusNode: focusNode,
                          decoration: InputDecoration(
                            labelText: 'Item Name',
                            hintText: 'e.g. Seeds, Fertilizers, Gasoline',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // AMOUNT FIELD (DECIMAL KEYPAD >= 0)
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Amount (₱)',
                        hintText: '0.00',
                        prefixText: '₱ ',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // DATE PICKER
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: innerCtx,
                                initialDate: selectedDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(const Duration(days: 365)),
                              );
                              if (picked != null) {
                                setSheetState(() => selectedDate = picked);
                              }
                            },
                            icon: const Icon(Icons.calendar_today, size: 16, color: _darkGreen),
                            label: Text('Date: ${_formatDate(selectedDate)}'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // NOTES FIELD
                    TextField(
                      controller: notesController,
                      decoration: InputDecoration(
                        labelText: 'Notes (Optional)',
                        hintText: 'e.g. Purchased from Agrivet Supply Store',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 16),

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
                                style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final nameVal = itemNameController.text.trim();
                                if (nameVal.isEmpty) {
                                  setSheetState(() => errorMessage = 'Please enter an item name.');
                                  return;
                                }

                                final parsedAmount = double.tryParse(amountController.text.trim());
                                if (parsedAmount == null || parsedAmount < 0) {
                                  setSheetState(() => errorMessage = 'Amount must be a number greater than or equal to 0.');
                                  return;
                                }

                                setSheetState(() {
                                  isSaving = true;
                                  errorMessage = null;
                                });

                                final selectedFarmId = FarmService.instance.selectedFarmId;
                                final item = OpexItem(
                                  id: existingItem?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                                  farmId: existingItem?.farmId ?? selectedFarmId,
                                  category: selectedCategory,
                                  itemName: nameVal,
                                  amount: parsedAmount,
                                  date: selectedDate,
                                  notes: notesController.text.trim(),
                                );

                                if (isEditing) {
                                  await _opexService.updateOpexItem(item);
                                } else {
                                  await _opexService.addOpexItem(item);
                                }

                                if (sheetCtx.mounted) {
                                  Navigator.pop(sheetCtx);
                                }
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('✅ Expense ${isEditing ? "updated" : "saved"}.'),
                                      backgroundColor: _darkGreen,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _primaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: isSaving
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : Text(
                                isEditing ? 'Save Changes' : 'Add Expense Item',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                      ),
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

  void _showDeleteConfirmation(OpexItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Expense Item?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to delete "${item.itemName}" (${_formatCurrency(item.amount)})?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _opexService.deleteOpexItem(item.id);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Item deleted.'),
                    backgroundColor: Colors.redAccent,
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
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_opexService, FarmService.instance]),
      builder: (context, _) {
        final selectedFarmId = FarmService.instance.selectedFarmId;
        final totalOpex = _opexService.getTotalOpex(farmId: selectedFarmId);
        final grossRevenue = _calculateGrossRevenue(selectedFarmId);
        final netProfit = grossRevenue - totalOpex;

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'OPEX & Financials',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            backgroundColor: Colors.white,
            foregroundColor: Colors.black87,
            elevation: 0.5,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // FINANCIAL SUMMARY CARD (A, B, B-A)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _primaryGreen.withValues(alpha: 0.3), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: _primaryGreen.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'TOTAL OPEX (A)',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatCurrency(totalOpex),
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.redAccent),
                              ),
                            ],
                          ),
                          Container(height: 32, width: 1, color: Colors.grey.shade200),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text(
                                'GROSS REVENUE (B)',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatCurrency(grossRevenue),
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.blue.shade700),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'NET PROFIT (B - A):',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black87),
                          ),
                          Text(
                            _formatCurrency(netProfit),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: netProfit >= 0 ? _darkGreen : Colors.red,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                const Text(
                  'EXPENSE CATEGORIES',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _darkGreen, letterSpacing: 0.8),
                ),
                const SizedBox(height: 10),

                // 3 CATEGORY ACCORDIONS
                ...OpexCategory.values.map((category) {
                  return _buildCategoryExpansionTile(category, selectedFarmId);
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategoryExpansionTile(OpexCategory category, int? selectedFarmId) {
    final subtotal = _opexService.getSubtotalForCategory(category, farmId: selectedFarmId);
    final categoryItems = _opexService
        .getItemsForFarm(selectedFarmId)
        .where((i) => i.category == category)
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: ExpansionTile(
        initiallyExpanded: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: const BoxDecoration(
            color: _lightGreenBg,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.receipt_long, color: _darkGreen, size: 20),
        ),
        title: Text(
          category.displayName,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        subtitle: Text(
          'Subtotal: ${_formatCurrency(subtotal)}',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _darkGreen),
        ),
        children: [
          const Divider(height: 1),
          if (categoryItems.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(
                'No expenses logged under ${category.displayName} yet.',
                style: const TextStyle(fontSize: 12, color: Colors.grey, fontStyle: FontStyle.italic),
              ),
            )
          else
            ...categoryItems.map((item) {
              return ListTile(
                dense: true,
                title: Text(item.itemName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(
                  '${_formatDate(item.date)}${item.notes.isNotEmpty ? " • ${item.notes}" : ""}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatCurrency(item.amount),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18, color: Colors.blueAccent),
                      onPressed: () => _showAddEditOpexSheet(existingItem: item),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                      onPressed: () => _showDeleteConfirmation(item),
                    ),
                  ],
                ),
              );
            }),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _showAddEditOpexSheet(defaultCategory: category),
                icon: const Icon(Icons.add, size: 16, color: _darkGreen),
                label: Text('Add Item to ${category.displayName}', style: const TextStyle(color: _darkGreen, fontSize: 12, fontWeight: FontWeight.bold)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _primaryGreen),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
