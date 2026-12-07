import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/auth_service.dart';

class DocumentUploadWidget extends StatefulWidget {
  final String label;
  final String fieldName; // 'profile_photo', 'valid_id', 'supporting_document'
  final String? initialUrl;
  final String? localFilePath;
  final bool isRegistered;
  final Function(String path)? onLocalPathPicked;
  final Function(String newUrl)? onReplaceSuccess;

  const DocumentUploadWidget({
    super.key,
    required this.label,
    required this.fieldName,
    this.initialUrl,
    this.localFilePath,
    this.isRegistered = false,
    this.onLocalPathPicked,
    this.onReplaceSuccess,
  });

  @override
  State<DocumentUploadWidget> createState() => _DocumentUploadWidgetState();
}

class _DocumentUploadWidgetState extends State<DocumentUploadWidget> {
  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);
  static const Color _lightGreenBg = Color(0xFFE8F5E9);

  String? _currentUrl;
  String? _selectedLocalPath;
  bool _isUploading = false;
  bool _hasLoadError = false;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
    _selectedLocalPath = widget.localFilePath;
  }

  @override
  void didUpdateWidget(covariant DocumentUploadWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUrl != null && widget.initialUrl!.isNotEmpty) {
      _currentUrl = widget.initialUrl;
    }
    if (widget.localFilePath != oldWidget.localFilePath) {
      _selectedLocalPath = widget.localFilePath;
    }
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final XFile? picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );

      if (picked != null) {
        setState(() {
          _selectedLocalPath = picked.path;
          _hasLoadError = false;
        });

        if (!widget.isRegistered) {
          // Pre-registration: local selection only
          widget.onLocalPathPicked?.call(picked.path);
        } else {
          // Post-registration: upload replacement to backend via PATCH /api/farmers/me/
          await _uploadReplacement(picked.path);
        }
      }
    } catch (e) {
      debugPrint('❌ Pick Image Error: $e');
    }
  }

  Future<void> _uploadReplacement(String path) async {
    setState(() {
      _isUploading = true;
    });

    final result = await AuthService().replaceProfileDocument(
      fieldName: widget.fieldName,
      localFilePath: path,
    );

    if (!mounted) return;

    if (result.success) {
      // Clear local path ONLY after backend 200/201 confirmation
      setState(() {
        _selectedLocalPath = null;
        if (result.updatedUrl != null && result.updatedUrl!.isNotEmpty) {
          _currentUrl = result.updatedUrl;
        }
        _isUploading = false;
        _hasLoadError = false;
      });

      if (result.updatedUrl != null) {
        widget.onReplaceSuccess?.call(result.updatedUrl!);
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ ${widget.label} replaced successfully.'),
          backgroundColor: _darkGreen,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      // Keep local path for retry on failure
      setState(() {
        _isUploading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ ${result.message}'),
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _restoreFromBackend() async {
    final fetched = await AuthService().fetchFarmerProfileAndFarm();
    if (fetched != null && mounted) {
      final String? restoredUrl = (fetched['${widget.fieldName}_url'] ?? fetched[widget.fieldName])?.toString();
      if (restoredUrl != null && restoredUrl.isNotEmpty) {
        setState(() {
          _currentUrl = restoredUrl;
          _hasLoadError = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasRemoteUrl = _currentUrl != null && _currentUrl!.isNotEmpty;
    final hasLocalPath = _selectedLocalPath != null && _selectedLocalPath!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _hasLoadError ? Colors.orange.shade300 : Colors.grey.shade200,
          width: _hasLoadError ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                widget.label,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              if (_isUploading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(color: _primaryGreen, strokeWidth: 2),
                )
              else if (widget.isRegistered)
                TextButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.sync, size: 16, color: _darkGreen),
                  label: const Text('Replace', style: TextStyle(color: _darkGreen, fontWeight: FontWeight.bold, fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // PREVIEW BOX
          if (_hasLoadError)
            InkWell(
              onTap: () async {
                await _restoreFromBackend();
                if (_hasLoadError) {
                  _pickImage();
                }
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Column(
                  children: const [
                    Icon(Icons.broken_image_outlined, color: Colors.orange, size: 32),
                    SizedBox(height: 8),
                    Text(
                      'Photo unavailable, tap to re-upload',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.orange),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else if (hasRemoteUrl)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                _currentUrl!,
                height: 160,
                width: double.infinity,
                fit: BoxFit.cover,
                loadingBuilder: (ctx, child, progress) {
                  if (progress == null) return child;
                  return Container(
                    height: 160,
                    width: double.infinity,
                    color: _lightGreenBg,
                    child: const Center(
                      child: CircularProgressIndicator(color: _primaryGreen),
                    ),
                  );
                },
                errorBuilder: (ctx, error, stackTrace) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_hasLoadError) {
                      setState(() => _hasLoadError = true);
                      _restoreFromBackend();
                    }
                  });
                  return const SizedBox.shrink();
                },
              ),
            )
          else if (hasLocalPath)
            Container(
              height: 120,
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _lightGreenBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle, color: _primaryGreen, size: 30),
                  const SizedBox(height: 6),
                  Text(
                    'Local file selected for upload',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _darkGreen),
                  ),
                ],
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: _pickImage,
              icon: const Icon(Icons.cloud_upload_outlined, color: _primaryGreen),
              label: Text('Select ${widget.label}', style: const TextStyle(color: _primaryGreen)),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
        ],
      ),
    );
  }
}
