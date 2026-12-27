import 'dart:async';
import '../sms_settings_screen.dart';
import '../../widgets/signup_style.dart';
import '../ratings/my_ratings_screen.dart';
import '../../services/ratings_service.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/auth_service.dart';
import '../../services/logistics_service.dart';
import '../../widgets/chat/chat_widgets.dart';
import 'logistics_common.dart';
import 'logistics_work_tabs.dart';
import 'logistics_strikes_screen.dart';
import '../settings_screen.dart';
import '../payouts_screen.dart';
import '../../services/payout_service.dart' show PayoutRole;
import '../../utils/password_validator.dart';
import '../../widgets/help_sheet.dart';
import '../../widgets/password_strength_indicator.dart';
import '../../localization/app_phrases.dart';
import '../../services/phone_alerts.dart';
import '../../utils/capitalize_input.dart';

/// Home of a logged-in logistics manager: Deliveries, Trips, Vehicles,
/// Messages and Profile, in the logistics light blue. Everything comes from
/// the backend's /api/movers/ routes; nothing is made up on the phone.
class LogisticsDashboardScreen extends StatefulWidget {
  const LogisticsDashboardScreen({super.key});

  @override
  State<LogisticsDashboardScreen> createState() => _LogisticsDashboardScreenState();
}

class _LogisticsDashboardScreenState extends State<LogisticsDashboardScreen> with WidgetsBindingObserver {
  static const int _deliveriesTab = 0;
  static const int _tripsTab = 1;
  static const int _vehiclesTab = 2;
  static const int _messagesTab = 3;

  /// New orders and messages are checked this often while the app is open.
  static const Duration _refreshEvery = Duration(seconds: 60);

  int _index = _deliveriesTab;
  Timer? _timer;
  bool _expiredDialogOpen = false;

  @override
  void initState() {
    super.initState();
    // Ratings Due: rate or skip first (opens the rating screen when due).
    RatingsDue.check(force: true);
    // Order updates in the phone's notification bar (asks once).
    PhoneAlerts.instance.askPermission();
    WidgetsBinding.instance.addObserver(this);
    AuthService.sessionExpired.addListener(_onSessionExpired);
    _refreshAll();
    _startTimer();
    // The short guide, the first time this account opens Home here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FirstTimeGuide.showIfNew(context, GuideRole.logistics);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    AuthService.sessionExpired.removeListener(_onSessionExpired);
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_refreshEvery, (_) => _refreshAll());
  }

  void _refreshAll() {
    if (!AuthService.isAuthenticated) return;
    LogisticsController.instance.refresh();
    LogisticsMessagesController.instance.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAll();
      _startTimer();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
    }
  }

  Future<void> _onSessionExpired() async {
    if (!AuthService.sessionExpired.value || _expiredDialogOpen || !mounted) return;
    _expiredDialogOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const TrText('Please log in again'),
        content: const TrText('Your session has expired.'),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: LogisticsColors.dark, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx),
            child: const TrText('Log in again'),
          ),
        ],
      ),
    );
    _expiredDialogOpen = false;
    if (mounted) await logoutLogistics(context);
  }

  void _select(int index) {
    setState(() => _index = index);
    if (index == _messagesTab) LogisticsMessagesController.instance.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_index != _deliveriesTab) {
          setState(() => _index = _deliveriesTab);
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            LogisticsDeliveriesTab(
              onOpenVehicles: () => _select(_vehiclesTab),
              onOpenTrips: () => _select(_tripsTab),
              onOpenMessages: () => _select(_messagesTab),
            ),
            const LogisticsTripsTab(),
            const _VehiclesTab(),
            const _MessagesTab(),
            _ProfileTab(onOpenTab: _select),
          ],
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: Listenable.merge([LogisticsController.instance, LogisticsMessagesController.instance]),
          builder: (context, _) {
            final waiting = LogisticsController.instance.waiting.length;
            final unread = LogisticsMessagesController.instance.unreadTotal;
            return BottomNavigationBar(
              currentIndex: _index,
              onTap: _select,
              type: BottomNavigationBarType.fixed,
              backgroundColor: AppColors.surface,
              selectedItemColor: LogisticsColors.dark,
              unselectedItemColor: Colors.grey.shade500,
              selectedFontSize: 12,
              unselectedFontSize: 12,
              selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700),
              items: [
                BottomNavigationBarItem(
                  icon: Badge(
                    isLabelVisible: waiting > 0,
                    label: TrText('$waiting'),
                    backgroundColor: const Color(0xFFE65100),
                    child: const Icon(Icons.inventory_2_outlined),
                  ),
                  activeIcon: const Icon(Icons.inventory_2),
                  label: context.tr('Deliveries'),
                ),
                BottomNavigationBarItem(icon: const Icon(Icons.route_outlined), activeIcon: const Icon(Icons.route), label: context.tr('Trips')),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.local_shipping_outlined),
                  activeIcon: const Icon(Icons.local_shipping),
                  label: context.tr('Vehicles'),
                ),
                BottomNavigationBarItem(
                  icon: Badge(
                    isLabelVisible: unread > 0,
                    label: TrText(unread > 99 ? '99+' : '$unread'),
                    child: const Icon(Icons.chat_bubble_outline),
                  ),
                  activeIcon: const Icon(Icons.chat_bubble),
                  label: context.tr('Messages'),
                ),
                BottomNavigationBarItem(icon: const Icon(Icons.person_outline), activeIcon: const Icon(Icons.person), label: context.tr('Profile')),
              ],
            );
          },
        ),
      ),
    );
  }
}

// --- Vehicles ---------------------------------------------------------------

class _VehiclesTab extends StatelessWidget {
  const _VehiclesTab();

  Future<void> _edit(BuildContext context, [LogisticsVehicle? vehicle]) async {
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _VehicleSheet(vehicle: vehicle),
    );
    if (saved == null || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(saved)));
    await LogisticsController.instance.refresh();
  }

  Future<void> _editDriver(BuildContext context, [LogisticsDriver? driver]) async {
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _DriverSheet(driver: driver),
    );
    if (saved == null || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(saved)));
    await LogisticsController.instance.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final data = LogisticsController.instance;
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) => Scaffold(
        backgroundColor: AppColors.page,
        appBar: logisticsAppBar(title: 'Vehicles', subtitle: 'Your trucks and drivers'),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(context),
          backgroundColor: LogisticsColors.dark,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add),
          label: const TrText('Add vehicle'),
        ),
        body: RefreshIndicator(
          color: LogisticsColors.dark,
          onRefresh: data.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              if (data.hasLoaded && data.vehicles.isEmpty)
                const EmptyState(
                  icon: Icons.local_shipping_outlined,
                  title: 'No vehicles yet',
                  message: 'Add your trucks so you can plan trips. The weight capacity decides which orders fit.',
                ),
              for (final v in data.vehicles)
                Builder(builder: (context) {
                  final trip = data.activeTripOf(v.id);
                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                      onTap: () => _edit(context, v),
                      leading: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AppColors.pale(LogisticsColors.light), borderRadius: BorderRadius.circular(12)),
                        child: const Icon(Icons.local_shipping, color: LogisticsColors.dark),
                      ),
                      title: TrText('${v.model} • ${v.plateNumber}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: TrText(
                        [
                          'Up to ${formatKg(v.maxWeightKg)}',
                          if (v.maxVolumeM3 != null) '${v.maxVolumeM3!.toStringAsFixed(1)} m³',
                          if (v.refrigerated) 'Refrigerated',
                          if (v.airConditioned == true) 'Air-conditioned',
                          trip == null ? 'Available' : 'On trip #${trip.tripId}',
                        ].join(' • '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                    ),
                  );
                }),
              // Drivers: every trip needs one (a Driver with a vehicle).
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 0, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TrText(
                        'DRIVERS',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: AppColors.textMuted),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _editDriver(context),
                      icon: const Icon(Icons.person_add_alt, size: 18),
                      label: const TrText('Add driver'),
                      style: TextButton.styleFrom(foregroundColor: LogisticsColors.dark),
                    ),
                  ],
                ),
              ),
              if (data.hasLoaded && data.drivers.isEmpty)
                Padding(
                  padding: EdgeInsets.only(left: 4, bottom: 8),
                  child: TrText(
                    'No drivers yet. Every trip needs a driver: add the people who drive your trucks.',
                    style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                ),
              for (final dr in data.drivers)
                Builder(builder: (context) {
                  final trip = data.activeTripOfDriver(dr.id);
                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                      onTap: () => _editDriver(context, dr),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.pale(LogisticsColors.light),
                        child: Icon(Icons.badge_outlined, color: LogisticsColors.dark),
                      ),
                      title: Text(dr.fullName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: TrText(
                        [
                          'License ${dr.licenceNumber}',
                          if (dr.licenceExpiry != null) 'expires ${formatDay(dr.licenceExpiry)}',
                          trip == null ? 'Available' : 'On trip #${trip.tripId}',
                        ].join(' • '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add or change a Driver: name, phone, license number and expiry.
class _DriverSheet extends StatefulWidget {
  final LogisticsDriver? driver;
  const _DriverSheet({this.driver});

  @override
  State<_DriverSheet> createState() => _DriverSheetState();
}

class _DriverSheetState extends State<_DriverSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.driver?.fullName ?? '');
  late final TextEditingController _phone = TextEditingController(text: SignUpStyle.localMobile(widget.driver?.phoneNumber));
  late final TextEditingController _licence = TextEditingController(text: widget.driver?.licenceNumber ?? '');
  late DateTime? _expiry = widget.driver?.licenceExpiry;
  bool _saving = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _licence.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 15),
    );
    if (picked != null && mounted) setState(() => _expiry = picked);
  }

  Future<void> _save() async {
    final errors = <String, String>{
      if (_name.text.trim().isEmpty) 'full_name': 'Enter the driver\'s name.',
      if (_phone.text.trim().isEmpty)
        'phone_number': 'Enter the driver\'s phone number.'
      else if (SignUpStyle.checkMobile(_phone.text) != null)
        'phone_number': SignUpStyle.mobileError,
      if (_licence.text.trim().isEmpty)
        'licence_number': 'Enter the license number.'
      else if (SignUpStyle.checkLicense(_licence.text) != null)
        'licence_number': SignUpStyle.licenseError,
    };
    if (errors.isNotEmpty) {
      setState(() => _fieldErrors = errors);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _fieldErrors = const {};
    });
    final result = await LogisticsService.instance.saveDriver(
      id: widget.driver?.id,
      fullName: _name.text.trim(),
      phoneNumber: _phone.text.trim(),
      licenceNumber: _licence.text.trim(),
      licenceExpiry: _expiry,
    );
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, widget.driver == null ? 'Driver added.' : 'Driver saved.');
      return;
    }
    if (result.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _saving = false;
      _error = result.fieldErrors.isEmpty ? result.message : null;
      _fieldErrors = result.fieldErrors;
    });
  }

  Future<void> _delete() async {
    final driver = widget.driver;
    if (driver == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText('Remove ${driver.fullName}?'),
        content: const TrText('They will no longer be offered when you plan a trip.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Keep')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    final result = await LogisticsService.instance.deleteDriver(driver.id);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, 'Driver removed.');
      return;
    }
    setState(() {
      _saving = false;
      _error = result.message;
    });
  }

  InputDecoration _field(String label, String key, {IconData? icon, String? hint}) => InputDecoration(
        labelText: context.tr(label),
        hintText: hint == null ? null : context.tr(hint),
        // The server spells it "licence"; the app says "license".
        errorText: _fieldErrors[key] == null
            ? null
            : context.tr(_fieldErrors[key]!).replaceAll('licence', 'license').replaceAll('Licence', 'License'),
        prefixIcon: icon == null ? null : Icon(icon),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TrText(
                      widget.driver == null ? 'Add driver' : 'Edit driver',
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('Close'),
                    icon: const Icon(Icons.close),
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              TrText(
                'Drivers are kept on your company\'s record. They don\'t log in; you plan their trips here.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              TextField(
                inputFormatters: [CapitalizeInput.words],
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: _field('Full name', 'full_name', icon: Icons.person_outline),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                inputFormatters: SignUpStyle.mobileDigits,
                decoration: _field('Phone number', 'phone_number', icon: Icons.phone_outlined),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _licence,
                textCapitalization: TextCapitalization.characters,
                // Letters first, then digits: the keyboard shows letters.
                keyboardType: TextInputType.visiblePassword,
                autocorrect: false,
                enableSuggestions: false,
                inputFormatters: SignUpStyle.licenseDigits,
                decoration: _field('Driver\'s license number', 'licence_number', icon: Icons.badge_outlined, hint: 'e.g. N01-23-456789'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickExpiry,
                icon: const Icon(Icons.event_outlined),
                label: _expiry == null
                    ? const TrText('License expiry (optional)')
                    : TrText('License expires {date}', values: {'date': formatDay(_expiry)}),
                style: OutlinedButton.styleFrom(
                  foregroundColor: LogisticsColors.dark,
                  minimumSize: const Size(48, 48),
                  alignment: Alignment.centerLeft,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontSize: 13)),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: LogisticsColors.dark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : const TrText('Save driver', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              if (widget.driver != null)
                TextButton(
                  onPressed: _saving ? null : _delete,
                  style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
                  child: const TrText('Remove driver'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VehicleSheet extends StatefulWidget {
  final LogisticsVehicle? vehicle;
  const _VehicleSheet({this.vehicle});

  @override
  State<_VehicleSheet> createState() => _VehicleSheetState();
}

class _VehicleSheetState extends State<_VehicleSheet> {
  late final TextEditingController _model = TextEditingController(text: widget.vehicle?.model ?? '');
  late final TextEditingController _plate = TextEditingController(text: widget.vehicle?.plateNumber ?? '');
  late final TextEditingController _kg =
      TextEditingController(text: widget.vehicle?.maxWeightKg?.toStringAsFixed(0) ?? '');
  late final TextEditingController _m3 =
      TextEditingController(text: widget.vehicle?.maxVolumeM3?.toStringAsFixed(1) ?? '');
  late bool _refrigerated = widget.vehicle?.refrigerated ?? false;
  late bool _airCon = widget.vehicle?.airConditioned ?? false;

  bool _saving = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    _model.dispose();
    _plate.dispose();
    _kg.dispose();
    _m3.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final kg = double.tryParse(_kg.text.trim().replaceAll(',', ''));
    final m3 = double.tryParse(_m3.text.trim().replaceAll(',', ''));
    final errors = <String, String>{
      if (_model.text.trim().isEmpty) 'truck_model': 'Enter the truck model.',
      if (_plate.text.trim().isEmpty) 'plate_number': 'Enter the plate number.',
      if (kg == null || kg <= 0) 'max_weight_capacity_kg': 'Enter how many kg it can carry.',
      if (m3 == null || m3 <= 0) 'max_volume_capacity_m3': 'Enter the cargo space in m³.',
    };
    if (errors.isNotEmpty) {
      setState(() => _fieldErrors = errors);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _fieldErrors = const {};
    });
    final result = await LogisticsService.instance.saveVehicle(
      id: widget.vehicle?.id,
      model: _model.text.trim(),
      plateNumber: _plate.text.trim().toUpperCase(),
      maxWeightKg: kg!,
      maxVolumeM3: m3!,
      refrigerated: _refrigerated,
      airConditioned: _airCon,
      bodyType: widget.vehicle?.bodyType ?? 1,
    );
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, widget.vehicle == null ? 'Vehicle added.' : 'Vehicle saved.');
      return;
    }
    if (result.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _saving = false;
      _fieldErrors = result.fieldErrors;
      _error = result.fieldErrors.isEmpty ? result.message : null;
    });
  }

  Future<void> _delete() async {
    final vehicle = widget.vehicle;
    if (vehicle == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Remove this vehicle?'),
        content: TrText('${vehicle.model} • ${vehicle.plateNumber} will no longer be used for trips.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Keep')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Remove'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _saving = true);
    final result = await LogisticsService.instance.deleteVehicle(vehicle.id);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, 'Vehicle removed.');
      return;
    }
    if (result.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _saving = false;
      _error = result.message;
    });
  }

  InputDecoration _decoration(String label, String field, {String? suffix}) => InputDecoration(
        labelText: label,
        suffixText: suffix,
        errorText: _fieldErrors[field],
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LogisticsColors.dark),
        ),
      );

  @override
  Widget build(BuildContext context) {
    const number = TextInputType.numberWithOptions(decimal: true);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TrText(
                      widget.vehicle == null ? 'Add vehicle' : 'Edit vehicle',
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(inputFormatters: [CapitalizeInput.words], textCapitalization: TextCapitalization.words, controller: _model, enabled: !_saving, decoration: _decoration('Truck model', 'truck_model')),
              const SizedBox(height: 12),
              TextField(
                inputFormatters: [CapitalizeInput.capitals],
                controller: _plate,
                enabled: !_saving,
                textCapitalization: TextCapitalization.characters,
                decoration: _decoration('Plate number', 'plate_number'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _kg,
                      enabled: !_saving,
                      keyboardType: number,
                      decoration: _decoration('Max load', 'max_weight_capacity_kg', suffix: 'kg'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _m3,
                      enabled: !_saving,
                      keyboardType: number,
                      decoration: _decoration('Cargo space', 'max_volume_capacity_m3', suffix: 'm³'),
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: LogisticsColors.dark,
                title: const TrText('Refrigerated'),
                value: _refrigerated,
                onChanged: _saving ? null : (v) => setState(() => _refrigerated = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: LogisticsColors.dark,
                title: const TrText('Air-conditioned'),
                value: _airCon,
                onChanged: _saving ? null : (v) => setState(() => _airCon = v),
              ),
              if (_error != null) TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontSize: 13)),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: LogisticsColors.dark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : TrText(widget.vehicle == null ? 'Add vehicle' : 'Save', style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              if (widget.vehicle != null)
                TextButton(
                  onPressed: _saving ? null : _delete,
                  style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade600)),
                  child: const TrText('Remove vehicle'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- Messages ---------------------------------------------------------------

class _MessagesTab extends StatelessWidget {
  const _MessagesTab();

  @override
  Widget build(BuildContext context) {
    final inbox = LogisticsMessagesController.instance;
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: logisticsAppBar(title: 'Messages', subtitle: 'Chats with farmers and buyers'),
      body: RefreshIndicator(
        color: LogisticsColors.dark,
        onRefresh: inbox.refresh,
        child: ListenableBuilder(
          listenable: inbox,
          builder: (context, _) {
            final chats = inbox.conversations.where((c) => !c.blockedByMe).toList();
            if (chats.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  if (!inbox.hasLoaded && inbox.error == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: Center(child: CircularProgressIndicator(color: LogisticsColors.dark)),
                    )
                  else
                    EmptyState(
                      icon: Icons.chat_bubble_outline,
                      title: inbox.error != null ? 'Couldn\'t load messages' : 'No messages yet',
                      message: inbox.error?.message ??
                          'Open a delivery and tap Farmer or Buyer to start a chat about pickup or drop-off.',
                    ),
                ],
              );
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: chats.length,
              separatorBuilder: (_, _) => Divider(height: 1, indent: 76, color: Colors.grey.shade200),
              itemBuilder: (context, i) {
                final c = chats[i];
                return ConversationTile(
                  conversation: c,
                  palette: logisticsChatPalette,
                  avatar: ChatRoleAvatar(participant: c.participant),
                  subtitle: conversationSubtitle(c, blockedWord: roleWord(c.participant)),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => LogisticsChatScreen(conversation: c)),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// --- Profile ----------------------------------------------------------------

class _ProfileTab extends StatefulWidget {
  /// Opens another dashboard tab (for the tappable numbers).
  final ValueChanged<int> onOpenTab;

  const _ProfileTab({required this.onOpenTab});

  @override
  State<_ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<_ProfileTab> {
  bool _loadingProfile = false;

  @override
  void initState() {
    super.initState();
    // The login answer has no profile details; GET /api/movers/me/ does.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reloadProfile());
  }

  Future<void> _reloadProfile() async {
    if (_loadingProfile || !mounted) return;
    setState(() => _loadingProfile = true);
    await AuthService().fetchLogisticsProfile();
    await AuthService.persistSession();
    if (mounted) setState(() => _loadingProfile = false);
  }

  Future<void> _refresh() => Future.wait([_reloadProfile(), LogisticsController.instance.refresh()]);

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(text)));
  }

  Future<void> _openSheet(Widget sheet, String doneMessage) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => sheet,
    );
    if (saved == true && mounted) {
      setState(() {});
      _snack(doneMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = LogisticsController.instance;
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final user = AuthService.currentUserData ?? const <String, dynamic>{};
        final org = user['organization'] is Map ? user['organization'] as Map : const {};
        String text(dynamic v) => (v ?? '').toString().trim();
        final company = logisticsCompanyName();
        final person = [text(user['first_name']), text(user['last_name'])].where((s) => s.isNotEmpty).join(' ');
        final lines = <(IconData, String)>[
          if (person.isNotEmpty) (Icons.person_outline, person),
          if (text(user['username']).isNotEmpty) (Icons.alternate_email, text(user['username'])),
          if (text(user['phone_number']).isNotEmpty) (Icons.phone_outlined, text(user['phone_number'])),
          if (text(org['contact_phone']).isNotEmpty) (Icons.business_outlined, 'Company: ${text(org['contact_phone'])}'),
          if (text(org['contact_email']).isNotEmpty) (Icons.mail_outline, text(org['contact_email'])),
        ];
        final activeTrips = data.trips.where((t) => t.isActive).length;
        final missing = company == null && lines.isEmpty;

        return Scaffold(
          backgroundColor: AppColors.page,
          appBar: logisticsAppBar(title: 'Profile', subtitle: 'Your logistics account'),
          body: RefreshIndicator(
            color: LogisticsColors.dark,
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: LogisticsColors.dark,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                            child: const Icon(Icons.local_shipping, color: LogisticsColors.dark, size: 30),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const TrText(
                                  'LOGISTICS',
                                  style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1),
                                ),
                                TrText(
                                  company ?? (_loadingProfile ? 'Loading…' : 'Logistics company'),
                                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      for (final (icon, value) in lines)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Icon(icon, size: 15, color: Colors.white),
                              const SizedBox(width: 8),
                              Expanded(child: TrText(value, style: const TextStyle(color: Colors.white, fontSize: 13))),
                            ],
                          ),
                        ),
                      if (missing && !_loadingProfile)
                        const TrText(
                          'Your account details didn\'t load. Pull down to try again.',
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => _openSheet(const _EditProfileSheet(), 'Your profile was updated.'),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const TrText('Edit profile', style: TextStyle(fontWeight: FontWeight.bold)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: LogisticsColors.dark,
                            backgroundColor: AppColors.surface,
                            side: BorderSide.none,
                            minimumSize: const Size(48, 46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _Stat(value: '${data.vehicles.length}', label: 'Vehicles', onTap: () => widget.onOpenTab(2)),
                    const SizedBox(width: 10),
                    _Stat(value: '$activeTrips', label: 'Active trips', onTap: () => widget.onOpenTab(1)),
                    const SizedBox(width: 10),
                    _Stat(value: '${data.delivered.length}', label: 'Delivered', onTap: () => widget.onOpenTab(0)),
                  ],
                ),
                const SizedBox(height: 22),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: TrText(
                    'ACCOUNT & SETTINGS',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.ink(Colors.grey.shade600), letterSpacing: 1),
                  ),
                ),
                _MenuCard(rows: [
                  _MenuRow(
                    icon: Icons.person_outline,
                    title: 'Edit profile',
                    onTap: () => _openSheet(const _EditProfileSheet(), 'Your profile was updated.'),
                  ),
                  _MenuRow(
                    icon: Icons.lock_outline,
                    title: 'Change password',
                    onTap: () => _openSheet(const _ChangePasswordSheet(), 'Your password was changed.'),
                  ),
                  _MenuRow(
                    icon: Icons.flag_outlined,
                    title: 'Strikes',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const LogisticsStrikesScreen()),
                    ),
                  ),
                  _MenuRow(
                    icon: Icons.sms_outlined,
                    title: 'Text messages and alerts',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SmsSettingsScreen()),
                    ),
                  ),
                  _MenuRow(
                    icon: Icons.star_outline_rounded,
                    title: 'Ratings',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const MyRatingsScreen()),
                    ),
                  ),
                  _MenuRow(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Payouts & GCash number',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PayoutsScreen(
                          role: PayoutRole.mover,
                          accent: LogisticsColors.dark,
                          light: LogisticsColors.light,
                        ),
                      ),
                    ),
                  ),
                  _MenuRow(
                    icon: Icons.text_fields,
                    title: 'Language & font size',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen(forLogistics: true)),
                    ),
                  ),
                  _MenuRow(
                    icon: Icons.help_outline,
                    title: 'Help',
                    onTap: () => showHelpCenter(context, GuideRole.logistics),
                  ),
                ]),
                const SizedBox(height: 16),
                _MenuCard(rows: [
                  _MenuRow(
                    icon: Icons.logout,
                    title: 'Log out',
                    danger: true,
                    onTap: () => confirmLogoutLogistics(context),
                  ),
                ]),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  final VoidCallback onTap;
  const _Stat({required this.value, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                TrText(label, style: TextStyle(fontSize: 11.5, color: AppColors.ink(Colors.grey.shade600))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool danger;
  const _MenuRow({required this.icon, required this.title, required this.onTap, this.danger = false});
}

class _MenuCard extends StatelessWidget {
  final List<_MenuRow> rows;
  const _MenuCard({required this.rows});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 60, color: Colors.grey.shade200),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: rows[i].onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: rows[i].danger ? Colors.red.shade50 : AppColors.pale(LogisticsColors.light),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(rows[i].icon, size: 20, color: rows[i].danger ? Colors.red.shade600 : LogisticsColors.dark),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TrText(
                            rows[i].title,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: rows[i].danger ? Colors.red.shade600 : AppColors.text,
                            ),
                          ),
                        ),
                        if (!rows[i].danger) Icon(Icons.chevron_right, color: Colors.grey.shade400),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// --- Edit profile and password (PATCH /api/movers/me/) --------------------

InputDecoration _field(String label, {String? error, Widget? suffix}) => InputDecoration(
      labelText: label,
      errorText: error,
      errorMaxLines: 3,
      suffixIcon: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: LogisticsColors.dark),
      ),
    );

/// Title, fields, error line and a save button, for the two sheets below.
Widget _sheetFrame(
  BuildContext context, {
  required String title,
  required List<Widget> fields,
  required bool saving,
  required VoidCallback onSave,
  required String saveLabel,
  String? error,
}) {
  return Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: TrText(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: saving ? null : () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...fields,
            if (error != null) ...[
              const SizedBox(height: 8),
              TrText(error, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontSize: 13)),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: saving ? null : onSave,
              style: ElevatedButton.styleFrom(
                backgroundColor: LogisticsColors.dark,
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : TrText(saveLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _EditProfileSheet extends StatefulWidget {
  const _EditProfileSheet();

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  final Map<String, dynamic> _user = Map<String, dynamic>.from(AuthService.currentUserData ?? const {});
  late final TextEditingController _first = TextEditingController(text: _text('first_name'));
  late final TextEditingController _middle = TextEditingController(text: _text('middle_name'));
  late final TextEditingController _last = TextEditingController(text: _text('last_name'));
  late final TextEditingController _username = TextEditingController(text: _text('username'));
  bool _saving = false;
  Map<String, String> _errors = const {};
  String? _message;

  String _text(String key) => (_user[key] ?? '').toString().trim();

  @override
  void dispose() {
    _first.dispose();
    _middle.dispose();
    _last.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final values = {
      'first_name': _first.text.trim(),
      'middle_name': _middle.text.trim(),
      'last_name': _last.text.trim(),
      'username': _username.text.trim(),
    };
    final errors = <String, String>{
      if (values['first_name']!.isEmpty) 'first_name': 'Enter your first name.',
      if (values['last_name']!.isEmpty) 'last_name': 'Enter your last name.',
      if (values['username']!.isEmpty)
        'username': 'Enter a username.'
      else if (values['username']!.contains(RegExp(r'\s')))
        'username': 'A username can\'t have spaces.',
    };
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }
    final changes = {
      for (final e in values.entries)
        if (e.value != _text(e.key)) e.key: e.value,
    };
    if (changes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
      _message = null;
    });
    final result = await LogisticsService.instance.updateProfile(changes);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
      return;
    }
    if (result.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _saving = false;
      _errors = result.fieldErrors;
      _message = result.fieldErrors.isEmpty ? result.message : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _sheetFrame(
      context,
      title: 'Edit profile',
      saving: _saving,
      onSave: _save,
      saveLabel: 'Save changes',
      error: _message,
      fields: [
        TextField(inputFormatters: [CapitalizeInput.words], controller: _first, enabled: !_saving, textCapitalization: TextCapitalization.words, decoration: _field('First name', error: _errors['first_name'])),
        const SizedBox(height: 12),
        TextField(inputFormatters: [CapitalizeInput.words], controller: _middle, enabled: !_saving, textCapitalization: TextCapitalization.words, decoration: _field('Middle name (optional)', error: _errors['middle_name'])),
        const SizedBox(height: 12),
        TextField(inputFormatters: [CapitalizeInput.words], controller: _last, enabled: !_saving, textCapitalization: TextCapitalization.words, decoration: _field('Last name', error: _errors['last_name'])),
        const SizedBox(height: 12),
        TextField(controller: _username, enabled: !_saving, autocorrect: false, decoration: _field('Username', error: _errors['username'])),
      ],
    );
  }
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet();

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final TextEditingController _new = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  bool _show = false;
  bool _saving = false;
  String? _newError;
  String? _confirmError;
  String? _message;

  @override
  void dispose() {
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final password = _new.text;
    final newError = PasswordValidator.validatePasswordString(password);
    final confirmError = _confirm.text != password ? 'The passwords don\'t match.' : null;
    if (newError != null || confirmError != null) {
      setState(() {
        _newError = newError;
        _confirmError = confirmError;
      });
      return;
    }
    setState(() {
      _saving = true;
      _newError = null;
      _confirmError = null;
      _message = null;
    });
    final result = await LogisticsService.instance.updateProfile({'new_password': password});
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
      return;
    }
    if (result.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _saving = false;
      _newError = result.fieldErrors['new_password'];
      _message = _newError == null ? result.message : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final eye = IconButton(
      tooltip: _show ? 'Hide password' : 'Show password',
      icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: Colors.grey),
      onPressed: () => setState(() => _show = !_show),
    );
    return _sheetFrame(
      context,
      title: 'Change password',
      saving: _saving,
      onSave: _save,
      saveLabel: 'Change password',
      error: _message,
      fields: [
        TrText(
          'You stay logged in on this phone. Use the new password the next time you log in.',
          style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700)),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _new,
          enabled: !_saving,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() => _newError = null),
          decoration: _field('New password', error: _newError, suffix: eye),
        ),
        const SizedBox(height: 8),
        PasswordStrengthIndicator(password: _new.text),
        const SizedBox(height: 12),
        TextField(
          controller: _confirm,
          enabled: !_saving,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          decoration: _field('Confirm new password', error: _confirmError),
        ),
      ],
    );
  }
}
