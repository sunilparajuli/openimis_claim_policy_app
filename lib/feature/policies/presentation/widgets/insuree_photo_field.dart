import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

class InsureePhotoValue {
  const InsureePhotoValue({required this.filename, required this.base64Data});

  final String filename;
  final String base64Data;
}

class InsureePhotoField extends StatefulWidget {
  const InsureePhotoField({required this.onChanged, super.key, this.value});

  final InsureePhotoValue? value;
  final ValueChanged<InsureePhotoValue?> onChanged;

  @override
  State<InsureePhotoField> createState() => _InsureePhotoFieldState();
}

class _InsureePhotoFieldState extends State<InsureePhotoField> {
  final ImagePicker _picker = ImagePicker();
  Uint8List? _preview;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _setPreview(widget.value);
    _recoverLostImage();
  }

  @override
  void didUpdateWidget(covariant InsureePhotoField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value?.base64Data != widget.value?.base64Data) {
      _setPreview(widget.value);
    }
  }

  void _setPreview(InsureePhotoValue? value) {
    try {
      _preview = value == null ? null : base64Decode(value.base64Data);
    } on FormatException {
      _preview = null;
    }
  }

  Future<void> _recoverLostImage() async {
    final response = await _picker.retrieveLostData();
    if (response.isEmpty || response.files?.isEmpty != false) return;
    await _accept(response.files!.first);
  }

  Future<void> _chooseSource() async {
    final source = await showAppBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(context.tr('Take photo')),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(context.tr('Choose from gallery')),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    setState(() => _loading = true);
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 75,
        maxWidth: 1024,
        maxHeight: 1024,
        requestFullMetadata: false,
      );
      if (file != null) await _accept(file);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Unable to select photo.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _accept(XFile file) async {
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    final value = InsureePhotoValue(
      filename: file.name.isEmpty ? 'insuree-photo.jpg' : file.name,
      base64Data: base64Encode(bytes),
    );
    setState(() => _preview = bytes);
    widget.onChanged(value);
  }

  void _remove() {
    setState(() => _preview = null);
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: context.tr('Insuree photo'),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox.square(
                dimension: 88,
                child: _preview == null
                    ? ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: Icon(
                          Icons.person_outline_rounded,
                          size: 44,
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    : Image.memory(_preview!, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr('Insuree photo'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  AppButton(
                    variant: AppButtonVariant.secondary,
                    onPressed: _loading ? null : _chooseSource,
                    isLoading: _loading,
                    icon: const Icon(Icons.add_a_photo_outlined),
                    label: Text(
                      context.tr(_preview == null ? 'Add photo' : 'Replace'),
                    ),
                  ),
                  if (_preview != null)
                    AppButton(
                      variant: AppButtonVariant.text,
                      onPressed: _remove,
                      icon: const Icon(Icons.delete_outline),
                      label: Text(context.tr('Remove')),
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
