import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../widgets/crop_type_picker.dart';
import 'package:flutter/services.dart';

import '../../services/crop_service.dart';
import '../../services/farm_service.dart';
import '../../services/farmer_service.dart';
import '../../utils/crop_icons.dart';
import '../../utils/custom_crop.dart';
import '../../utils/number_input.dart';
import 'crop_sheet_common.dart';
import 'farm_form_sheet.dart';
import 'form_back_guard.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/more_info.dart';
import '../../utils/capitalize_input.dart';

/// Opens the sheet for publishing a new listing. Returns the message to show
/// once it is published, or null when the farmer closed the sheet.
Future<String?> showPublishListingSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    // Closes with Back or a tap outside (asks first if something was typed),
    // never with a swipe that would silently drop the farmer's input.
    enableDrag: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const PublishListingSheet(),
  );
}

/// Bottom sheet for publishing a new listing. It loads the farmer's own farms
/// and the server's crop types, so the listing is never attached to a
/// guessed farm or crop. A crop that is not in the list can be typed in
/// ("Type my crop", see [CustomCrop]). Pops the success message
/// once the listing is published.
class PublishListingSheet extends StatefulWidget {
  const PublishListingSheet({super.key});

  @override
  State<PublishListingSheet> createState() => _PublishListingSheetState();
}

class _PublishListingSheetState extends State<PublishListingSheet> {
  /// Dropdown value of "Type my crop".
  static const String _otherChoice = '__other_crop__';

  final _titleCtrl = TextEditingController();
  final _customNameCtrl = TextEditingController();
  final _customNameFocus = FocusNode();
  final _priceCtrl = TextEditingController();
  final _stockCtrl = TextEditingController();
  final _batchCtrl = TextEditingController();

  bool _isLoadingOptions = true;
  String? _optionsError;
  List<FarmModel> _farms = [];

  /// Every crop type the server sent with an id (used to match a typed crop).
  List<String> _serverTypes = [];

  /// The types in the dropdown: catch-alls like "Other" are left out, since
  /// "Type my crop" uses them and makes the farmer name the crop.
  List<String> _cropTypes = [];

  FarmModel? _selectedFarm;
  String? _selectedCropType;
  bool _isActive = true;
  bool _farmerDelivers = false;
  bool _isSubmitting = false;
  String? _errorText;
  String? _customNameError;

  bool get _isCustom => _selectedCropType == _otherChoice;

  /// Something typed or picked that Back would throw away.
  bool get _hasChanges =>
      _selectedCropType != null ||
      !_isActive ||
      _farmerDelivers ||
      [_titleCtrl, _customNameCtrl, _priceCtrl, _stockCtrl, _batchCtrl].any((c) => c.text.trim().isNotEmpty);

  /// A listed type that doesn't name the crop ("Other vegetables"): the
  /// title must then say what the crop is.
  bool get _needsTitle => !_isCustom && CustomCrop.isGenericType(_selectedCropType);

  @override
  void initState() {
    super.initState();
    // fetchFarms notifies FarmService listeners (the dashboard, the profile
    // tab) synchronously; doing that while this sheet is being built makes
    // them call setState during build. Start after the first frame instead.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadOptions();
    });
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _customNameCtrl.dispose();
    _customNameFocus.dispose();
    _priceCtrl.dispose();
    _stockCtrl.dispose();
    _batchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _isLoadingOptions = true;
      _optionsError = null;
    });

    final results = await Future.wait([
      FarmService.instance.fetchFarms(),
      CropService.fetchCropTypes(),
    ]);
    if (!mounted) return;

    final farms = results[0] as List<FarmModel>;
    // fetchCropTypes falls back to a built-in name list when the server is
    // unreachable; those names have no server id and can't be published.
    final types = (results[1] as List<String>).where((t) => CropService.getCropTypeId(t) != null).toList();

    setState(() {
      _isLoadingOptions = false;
      _farms = farms;
      _serverTypes = types;
      _cropTypes = types.where((t) => !CustomCrop.isFallbackType(t)).toList();
      if (_selectedCropType != null && _selectedCropType != _otherChoice && !_cropTypes.contains(_selectedCropType)) {
        _selectedCropType = null;
      }
      _selectedFarm = farms.length == 1 ? farms.first : FarmService.instance.selectedFarm;
      if (_selectedFarm != null && !farms.any((f) => f.id == _selectedFarm!.id)) _selectedFarm = null;
      if (types.isEmpty) {
        _optionsError = CropService.cropTypesEmptyOnServer
            ? 'No crop types can be listed yet. The FTH team still has to set a category for each crop type. Please try again later.'
            : 'Couldn\'t load crop types from the server. Check your connection and try again.';
      }
    });
  }

  void _onCropTypeChanged(String? type) {
    setState(() {
      _selectedCropType = type;
      _customNameError = null;
      _errorText = null;
    });
    // "Other": go straight to typing the crop's name.
    if (type == _otherChoice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _customNameFocus.requestFocus();
      });
    }
  }

  /// What a typed crop would be published as, with the current input.
  CustomCropChoice _customChoice() =>
      CustomCrop.choose(_customNameCtrl.text, title: _titleCtrl.text, types: _serverTypes);

  Future<void> _submit() async {
    final typedTitle = CustomCrop.clean(_titleCtrl.text);
    final price = DecimalInput.parse(_priceCtrl.text);
    // Blank stock = not harvested yet: 0 kg, and the crop calendar makes it a
    // Preorder later.
    final stockText = _stockCtrl.text.trim().isEmpty ? '0' : _stockCtrl.text;
    final stock = DecimalInput.parse(stockText);
    // Price must be more than 0, stock 0 or more (both in kg, 2 decimals).
    final priceError = DecimalInput.check(_priceCtrl.text, fieldName: 'Price per kg');
    final stockError = DecimalInput.check(stockText, fieldName: 'Available stock', allowZero: true);
    final nameError = _isCustom ? CustomCrop.validateName(_customNameCtrl.text) : null;
    final titleError = _needsTitle ? CustomCrop.validateTitle(typedTitle, customCrop: true) : null;
    final choice = (_isCustom && nameError == null) ? _customChoice() : null;
    final title = choice?.title ?? (typedTitle.isNotEmpty ? typedTitle : (_selectedCropType ?? ''));
    // Under "Other" the crop name is read back from the title, so check it
    // with the same rule the edit sheet uses; else later edits are blocked.
    final customTitleError =
        (choice != null && choice.usesFallback) ? CustomCrop.validateTitle(choice.title, customCrop: true) : null;

    String? error;
    if (_selectedFarm == null) {
      error = 'Choose which farm this crop is from.';
    } else if (_selectedCropType == null) {
      error = 'Choose a crop type, or "Other" if your crop is not in the list.';
    } else if (nameError != null) {
      error = 'Check the crop name above.';
    } else if (titleError != null) {
      error = '${context.tr('Listing title')}: ${context.tr(titleError)}';
    } else if (customTitleError != null) {
      error = '${context.tr('Listing title')}: ${context.tr(customTitleError)}';
    } else if (title.isEmpty) {
      error = 'Enter a listing title.';
    } else if (title.length > CustomCrop.maxLength) {
      error = 'Keep the listing title under ${CustomCrop.maxLength} characters.';
    } else if (priceError != null) {
      error = priceError;
    } else if (stockError != null) {
      error = stockError;
    }
    setState(() {
      _customNameError = nameError;
      _errorText = error;
    });
    if (error != null) return;

    setState(() => _isSubmitting = true);

    // A typed crop uses the type chosen for it. With no type at all, its
    // name is sent instead (for servers that can add new crops).
    final typeName = _isCustom ? choice!.cropType : _selectedCropType;
    final res = await FarmerService().publishListing(
      title: title,
      pricePerKg: price!,
      isActive: _isActive,
      farmerDelivers: _farmerDelivers,
      batchNumber: _batchCtrl.text.trim(),
      availableStockKg: stock,
      farmId: _selectedFarm!.id,
      cropTypeId: typeName == null ? null : CropService.getCropTypeId(typeName),
      cropName: typeName == null ? choice?.cropName : null,
    );
    if (!mounted) return;

    if (res.success) {
      Navigator.pop(context, _successMessage(choice));
    } else {
      // Keep the sheet open so the farmer doesn't have to retype everything.
      setState(() {
        _isSubmitting = false;
        _errorText = res.message;
      });
    }
  }

  String _successMessage(CustomCropChoice? choice) {
    if (choice == null) return context.tr('Crop listing published to the buyer marketplace!');
    if (choice.matched) {
      return context.trf('"{crop}" is already in the crop list as "{type}". Your listing is published!',
          {'crop': choice.cropName, 'type': context.cropName(choice.cropType)});
    }
    if (choice.usesFallback) {
      return context.trf('{crop} is published under "{type}". Buyers will see "{title}".',
          {'crop': choice.cropName, 'type': context.cropName(choice.cropType), 'title': choice.title});
    }
    return context.trf('{crop} was added to the crop list and published!', {'crop': choice.cropName});
  }

  InputDecoration _decoration(String label, {String? hint, String? prefix, String? suffix}) {
    return InputDecoration(
      labelText: context.tr(label),
      hintText: hint == null ? null : context.tr(hint),
      prefixText: prefix,
      suffixText: suffix,
      helperMaxLines: 4,
      errorMaxLines: 3,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FormBackGuard(
      isSheet: true,
      saving: _isSubmitting,
      hasChanges: () => _hasChanges,
      child: Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 24,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TrText(
                'Publish crop to buyer marketplace',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kSheetGreenDark),
              ),
              const SizedBox(height: 16),
              if (_isLoadingOptions)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator(color: kSheetGreen)),
                )
              else if (_farms.isEmpty)
                _buildNoFarmsMessage()
              else if (_optionsError != null)
                _buildOptionsError()
              else
                ..._buildForm(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoFarmsMessage() {
    return Column(
      children: [
        const Icon(Icons.landscape_outlined, size: 40, color: kSheetGreen),
        const SizedBox(height: 10),
        const TrText('Add a farm first', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const TrText(
          'Every listing belongs to one of your farms. Add your farm, then publish your crop.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppColors.grey),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: kSheetGreen),
          onPressed: () async {
            final added = await showFarmFormSheet(context: context);
            if (added && mounted) _loadOptions();
          },
          icon: const Icon(Icons.add, color: Colors.white),
          label: const TrText('Add Farm', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _buildOptionsError() {
    return Column(
      children: [
        Icon(Icons.cloud_off_rounded, size: 40, color: Colors.red.shade400),
        const SizedBox(height: 10),
        TrText(_optionsError!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: _loadOptions,
          style: TextButton.styleFrom(foregroundColor: kSheetGreenDark),
          icon: const Icon(Icons.refresh),
          label: const TrText('Try again'),
        ),
      ],
    );
  }

  List<Widget> _buildForm() {
    return [
      DropdownButtonFormField<int>(
        initialValue: _selectedFarm?.id,
        decoration: _decoration('Farm'),
        isExpanded: true,
        items: [
          for (final farm in _farms) DropdownMenuItem(value: farm.id, child: TrText(farm.name, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: _isSubmitting
            ? null
            : (id) => setState(() => _selectedFarm = _farms.firstWhere((f) => f.id == id)),
      ),
      const SizedBox(height: 12),
      // A search box and one group per Produce Category (128 crop types).
      InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _isSubmitting
            ? null
            : () async {
                final picked = await showCropTypePicker(
                  context,
                  types: _cropTypes,
                  otherValue: _otherChoice,
                  accent: kSheetGreenDark,
                  // A waiting proposal shows in the list once loaded again.
                  onProposed: _loadOptions,
                );
                if (picked != null && mounted) _onCropTypeChanged(picked);
              },
        child: InputDecorator(
          decoration: _decoration('Crop type').copyWith(suffixIcon: const Icon(Icons.arrow_drop_down)),
          isEmpty: _selectedCropType == null,
          child: _selectedCropType == null
              ? const SizedBox.shrink()
              : Text(
                  _isCustom ? context.tr('My own crop') : context.cropName(_selectedCropType),
                  overflow: TextOverflow.ellipsis,
                ),
        ),
      ),
      if (!_isCustom && _selectedCropType != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: ReferencePriceNote(price: CropService.cropTypeInfo[_selectedCropType!.toLowerCase()]?.referencePrice),
        ),
      if (_isCustom) ...[
        const SizedBox(height: 12),
        _buildCustomNameField(),
      ],
      const SizedBox(height: 12),
      _buildTitleField(),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _priceCtrl,
              enabled: !_isSubmitting,
              keyboardType: DecimalInput.keyboard,
              // Digits and one dot, at most 2 decimals (server: 12 digits, 2 decimals).
              inputFormatters: [DecimalInput.formatter(decimals: 2, maxIntegerDigits: 10)],
              decoration: _decoration('Price / kg', prefix: '₱ '),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _stockCtrl,
              enabled: !_isSubmitting,
              keyboardType: DecimalInput.keyboard,
              inputFormatters: [DecimalInput.formatter(decimals: 2, maxIntegerDigits: 10)],
              decoration: _decoration('Available stock', hint: '0', suffix: 'kg'),
            ),
          ),
        ],
      ),
      const Padding(
        padding: EdgeInsets.only(top: 6),
        child: MoreInfo(
          summary: 'Not harvested yet?',
          icon: Icons.help_outline,
          details: [
            'Not harvested yet? Leave stock empty (0 kg). After publishing, set the crop calendar so buyers can pre-order.',
          ],
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        textCapitalization: TextCapitalization.characters,
        controller: _batchCtrl,
        enabled: !_isSubmitting,
        inputFormatters: [CapitalizeInput.capitals, LengthLimitingTextInputFormatter(CustomCrop.maxLength)],
        decoration: _decoration('Batch number (optional)'),
      ),
      const SizedBox(height: 4),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeThumbColor: kSheetGreen,
        title: const TrText('Visible to buyers immediately', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        value: _isActive,
        onChanged: _isSubmitting ? null : (val) => setState(() => _isActive = val),
      ),
      FarmerDeliversSwitch(
        value: _farmerDelivers,
        onChanged: _isSubmitting ? null : (val) => setState(() => _farmerDelivers = val),
      ),
      const SizedBox(height: 8),
      if (_errorText != null) ...[
        FormErrorBanner(_errorText!),
        const SizedBox(height: 12),
      ],
      SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: kSheetGreen,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const ButtonSpinner()
              : const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TrText(
                    'Publish Produce Listing',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
        ),
      ),
    ];
  }

  /// The required "Crop name" field shown for "Other", with a live crop icon
  /// and a note on which crop type it will be listed under.
  Widget _buildCustomNameField() {
    return TextField(
      controller: _customNameCtrl,
      focusNode: _customNameFocus,
      enabled: !_isSubmitting,
      textCapitalization: TextCapitalization.sentences,
      inputFormatters: [CapitalizeInput.words, LengthLimitingTextInputFormatter(CustomCrop.maxLength)],
      onChanged: (_) => setState(() => _customNameError = null),
      decoration: _decoration('Crop name', hint: 'e.g. Dragon fruit').copyWith(
        prefixIcon: Padding(
          padding: const EdgeInsets.all(8),
          child: CropIconBox(icon: CropIcons.cropIconFor(_customNameCtrl.text), size: 32, radius: 8),
        ),
        errorText: _customNameError == null ? null : context.tr(_customNameError!),
        helperText: _customNameHelp(),
      ),
    );
  }

  /// Live note under "Crop name": which crop type the typed crop will use.
  String _customNameHelp() {
    if (CustomCrop.validateName(_customNameCtrl.text) != null) {
      return context.tr('Type your crop\'s name the way buyers should see it.');
    }
    final choice = _customChoice();
    if (choice.matched) {
      return context.trf('Found in the crop list as "{type}". We\'ll use that crop type.', {'type': context.cropName(choice.cropType)});
    }
    if (choice.usesFallback) {
      return context.trf('Not in the crop list yet. It will be listed under "{type}", and buyers will see "{crop}".',
          {'type': context.cropName(choice.cropType), 'crop': choice.cropName});
    }
    return context.trf('Not in the crop list yet. We\'ll ask the server to add "{crop}".', {'crop': choice.cropName});
  }

  Widget _buildTitleField() {
    String? hint;
    String? help;
    if (_isCustom) {
      hint = 'e.g. Red, Grade A';
      if (CustomCrop.validateName(_customNameCtrl.text) == null) help = context.trf('Buyers will see: {title}', {'title': _customChoice().title});
    } else if (_needsTitle) {
      hint = 'e.g. Upo';
      help = context.trf('"{type}" doesn\'t name the crop, so type your crop\'s name here.', {'type': context.cropName(_selectedCropType)});
    } else {
      hint = _selectedCropType != null ? context.trf('Defaults to "{crop}"', {'crop': context.cropName(_selectedCropType)}) : 'e.g. Fresh Yellow Corn (Mais)';
    }
    return TextField(
      controller: _titleCtrl,
      enabled: !_isSubmitting,
      textCapitalization: TextCapitalization.sentences,
      inputFormatters: [CapitalizeInput.words, LengthLimitingTextInputFormatter(CustomCrop.maxLength)],
      // Keeps the "Buyers will see" preview up to date.
      onChanged: _isCustom ? (_) => setState(() {}) : null,
      decoration: _decoration(
        _needsTitle ? 'Crop name (listing title)' : 'Listing title (optional)',
        hint: hint,
      ).copyWith(helperText: help),
    );
  }
}
