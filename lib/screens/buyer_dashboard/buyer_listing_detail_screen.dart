import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_marketplace_models.dart';
import '../../providers/buyer_marketplace_provider.dart';
import '../../services/buyer_marketplace_service.dart';

class BuyerListingDetailScreen extends StatefulWidget {
  final BuyerListing listing;

  const BuyerListingDetailScreen({super.key, required this.listing});

  @override
  State<BuyerListingDetailScreen> createState() => _BuyerListingDetailScreenState();
}

class _BuyerListingDetailScreenState extends State<BuyerListingDetailScreen> {
  static const Color primaryOrange = Color(0xFFF57C00);
  static const Color darkOrange = Color(0xFFE65100);
  static const Color lightOrangeBg = Color(0xFFFFF3E0);

  final _formKey = GlobalKey<FormState>();
  final TextEditingController _quantityController = TextEditingController(text: '100.00');
  final TextEditingController _deliveryDateController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  String? _quantityError;
  String? _deliveryDateError;
  String? _generalError;

  String? _currentAttemptIdempotencyKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = Provider.of<BuyerMarketplaceProvider>(context, listen: false);
      provider.loadDeliveryCompanies();
    });
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _deliveryDateController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDeliveryDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 2)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: primaryOrange,
              onPrimary: Colors.white,
              onSurface: Colors.black87,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      final formatted = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      setState(() {
        _deliveryDateController.text = formatted;
        _deliveryDateError = null;
      });
    }
  }

  bool _validateQuantity() {
    setState(() {
      _quantityError = null;
      _generalError = null;
    });

    final text = _quantityController.text.trim();
    final qty = double.tryParse(text);

    if (qty == null || qty < 0.01) {
      setState(() => _quantityError = 'Quantity must be at least 0.01 kg');
      return false;
    }

    if (qty > widget.listing.availableStockKg) {
      setState(() => _quantityError = 'Quantity cannot exceed available stock (${widget.listing.availableStockKg.toStringAsFixed(2)} kg)');
      return false;
    }

    return true;
  }

  Future<void> _executeReservation({bool confirmRepeat = false}) async {
    if (!_validateQuantity()) return;

    final provider = Provider.of<BuyerMarketplaceProvider>(context, listen: false);

    // Generate idempotency key ONCE per initial attempt and reuse on confirm_repeat retries
    if (!confirmRepeat || _currentAttemptIdempotencyKey == null) {
      _currentAttemptIdempotencyKey = BuyerMarketplaceService.generateUuidV4();
    }

    final double qty = double.parse(double.parse(_quantityController.text.trim()).toStringAsFixed(2));
    final companyId = provider.selectedDeliveryCompany?.id;
    final deliveryDate = _deliveryDateController.text.trim().isNotEmpty ? _deliveryDateController.text.trim() : null;

    final result = await provider.reserveOrder(
      listingId: widget.listing.listingId,
      quantityKg: qty,
      deliveryDate: deliveryDate,
      deliveryCompanyId: companyId,
      idempotencyKey: _currentAttemptIdempotencyKey!,
      confirmRepeat: confirmRepeat,
    );

    if (!mounted) return;

    if (result.status == 201 || result.status == 200) {
      _showSuccessDialog(result.message, result.order);
    } else if (result.status == 409 && result.isRepeatConfirmationRequired) {
      _showRepeatConfirmationDialog(result.existingOrderIds);
    } else if (result.status == 400 && result.fieldErrors.isNotEmpty) {
      setState(() {
        _quantityError = result.fieldErrors['quantity_kg'];
        _deliveryDateError = result.fieldErrors['delivery_date'];
        _generalError = result.fieldErrors['detail'] ?? result.message;
      });
    } else {
      setState(() {
        _generalError = result.message;
      });
    }
  }

  void _showRepeatConfirmationDialog(List<String> existingOrderIds) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: primaryOrange, size: 28),
            SizedBox(width: 10),
            Expanded(
              child: Text('Duplicate Order Notice', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'You have previously reserved an identical bulk order for this produce listing:',
              style: TextStyle(fontSize: 13, color: Colors.black87),
            ),
            const SizedBox(height: 10),
            if (existingOrderIds.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: lightOrangeBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Existing Order ID(s): ${existingOrderIds.join(', ')}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: darkOrange),
                ),
              ),
              const SizedBox(height: 10),
            ],
            const Text(
              'Would you like to confirm and place another separate bulk order anyway?',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black87),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryOrange,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _executeReservation(confirmRepeat: true);
            },
            child: const Text('Confirm Repeat Order', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showSuccessDialog(String message, BuyerOrder? order) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: primaryOrange, size: 28),
            SizedBox(width: 10),
            Text('Order Reserved!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          '$message\n\nOrder ID: ${order?.orderId ?? 'ORD-COMPLETED'}\nQuantity: ${order?.quantityKg.toStringAsFixed(2) ?? _quantityController.text} kg\nReservation Status: ${order?.reservationStatus ?? 'reserved'}',
          style: const TextStyle(fontSize: 13, color: Colors.black87, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryOrange,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.pop(context);
            },
            child: const Text('View My Orders', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<BuyerMarketplaceProvider>(context);

    final double qty = double.tryParse(_quantityController.text.trim()) ?? 0.0;
    final double liveTotal = qty * widget.listing.pricePerKg;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.listing.title,
          style: const TextStyle(color: Colors.black87, fontSize: 16, fontWeight: FontWeight.bold),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // HERO IMAGE / CROP EMOJI BANNER
            Container(
              width: double.infinity,
              height: 220,
              decoration: const BoxDecoration(
                color: lightOrangeBg,
              ),
              child: widget.listing.imageUrl != null && widget.listing.imageUrl!.isNotEmpty
                  ? Image.network(
                      widget.listing.imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _buildEmojiHero(),
                    )
                  : _buildEmojiHero(),
            ),

            Padding(
              padding: const EdgeInsets.all(20.0),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // TITLE & FARM INFO
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.listing.title,
                                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.black87),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.landscape, color: primaryOrange, size: 16),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      widget.listing.farmName,
                                      style: const TextStyle(fontSize: 13, color: Colors.black87, fontWeight: FontWeight.w600),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: lightOrangeBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '₱${widget.listing.pricePerKg.toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: primaryOrange),
                              ),
                              const Text('/ kg', style: TextStyle(fontSize: 11, color: darkOrange)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAFAFA),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.inventory_2_outlined, color: Colors.grey, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Available Stock: ${widget.listing.availableStockKg.toStringAsFixed(2)} kg',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 32),

                    // GROWTH STAGE TIMELINE
                    const Text(
                      'CROP GROWTH TIMELINE',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: primaryOrange, letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 12),
                    _buildGrowthTimeline(),
                    const Divider(height: 32),

                    // ORDER RESERVATION FORM
                    const Text(
                      'BULK ORDER RESERVATION',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Specify your volume requirements to reserve stock.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),

                    // QUANTITY FIELD
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ORDER QUANTITY (KG)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black87)),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _quantityController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() => _quantityError = null),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black87),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.scale_outlined, color: primaryOrange),
                            suffixText: 'kg',
                            hintText: 'Min 0.01 kg',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: primaryOrange, width: 2)),
                          ),
                        ),
                        if (_quantityError != null) ...[
                          const SizedBox(height: 4),
                          Text(_quantityError!, style: const TextStyle(fontSize: 11, color: Colors.red, fontWeight: FontWeight.bold)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),

                    // DELIVERY DATE PICKER (OPTIONAL)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('EXPECTED DELIVERY DATE (OPTIONAL)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black87)),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _deliveryDateController,
                          readOnly: true,
                          onTap: _selectDeliveryDate,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.calendar_today_outlined, color: primaryOrange),
                            suffixIcon: const Icon(Icons.keyboard_arrow_down, color: Colors.grey),
                            hintText: 'YYYY-MM-DD (Not in the past)',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                          ),
                        ),
                        if (_deliveryDateError != null) ...[
                          const SizedBox(height: 4),
                          Text(_deliveryDateError!, style: const TextStyle(fontSize: 11, color: Colors.red, fontWeight: FontWeight.bold)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),

                    // DELIVERY COMPANY PICKER (GET /api/businesses/delivery-companies/)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('SELECT LOGISTICS PROVIDER (OPTIONAL)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black87)),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade300),
                            color: const Color(0xFFFAFAFA),
                          ),
                          child: provider.isLoadingCompanies
                              ? const SizedBox(height: 48, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                              : DropdownButtonHideUnderline(
                                  child: DropdownButton<DeliveryCompany>(
                                    value: provider.selectedDeliveryCompany,
                                    isExpanded: true,
                                    hint: const Text('Choose Delivery Company', style: TextStyle(fontSize: 13, color: Colors.grey)),
                                    onChanged: (company) {
                                      provider.setSelectedDeliveryCompany(company);
                                    },
                                    items: provider.deliveryCompanies.map((c) {
                                      return DropdownMenuItem<DeliveryCompany>(
                                        value: c,
                                        child: Text('${c.name} (${c.estimatedDays ?? 'Express'})', style: const TextStyle(fontSize: 13, color: Colors.black87)),
                                      );
                                    }).toList(),
                                  ),
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // LIVE TOTAL SUMMARY CARD
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: lightOrangeBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: primaryOrange.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('ESTIMATED TOTAL', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: darkOrange)),
                              Text('${qty.toStringAsFixed(2)} kg × ₱${widget.listing.pricePerKg.toStringAsFixed(2)}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                            ],
                          ),
                          Text(
                            '₱${liveTotal.toStringAsFixed(2)}',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: primaryOrange),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (_generalError != null && _generalError!.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _generalError!,
                                style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryOrange,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 1,
                        ),
                        onPressed: provider.isReservingOrder ? null : () => _executeReservation(confirmRepeat: false),
                        child: provider.isReservingOrder
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Text('Reserve Bulk Order Now', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmojiHero() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(widget.listing.cropEmoji, style: const TextStyle(fontSize: 72)),
          const SizedBox(height: 8),
          Text(widget.listing.cropName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: darkOrange)),
        ],
      ),
    );
  }

  Widget _buildGrowthTimeline() {
    final stages = [
      {'key': 'land_preparation', 'label': 'Land Prep'},
      {'key': 'planting', 'label': 'Planting'},
      {'key': 'growing', 'label': 'Growing'},
      {'key': 'harvesting', 'label': 'Harvesting'},
      {'key': 'packing', 'label': 'Packing'},
    ];

    return SizedBox(
      height: 110,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: stages.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final st = stages[index];
          StagePhoto? match;
          for (var p in widget.listing.stagePhotos) {
            if (p.stage.toLowerCase() == st['key']) {
              match = p;
              break;
            }
          }

          final bool isAvailable = match != null && (match.takenOn != null || match.photoUrl != null);

          return Container(
            width: 130,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isAvailable ? lightOrangeBg : const Color(0xFFFAFAFA),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isAvailable ? primaryOrange : Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      st['label']!,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isAvailable ? darkOrange : Colors.grey),
                    ),
                    Icon(
                      isAvailable ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 14,
                      color: isAvailable ? primaryOrange : Colors.grey,
                    ),
                  ],
                ),
                Text(
                  match?.takenOn ?? 'Scheduled',
                  style: const TextStyle(fontSize: 10, color: Colors.black54),
                ),
                Text(
                  match?.caption ?? 'Stage logs',
                  style: const TextStyle(fontSize: 9, color: Colors.grey),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
