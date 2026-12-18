import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_form_rules.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `AddServices`: quantity is fixed to 1 and the amount is the service
/// price; for packages (`F` / `P`) the amount is the sum of the sub-service
/// and sub-item quantities times their package prices.
Future<ClaimedService?> showAddServiceSheet({
  required BuildContext context,
  required List<MedicalService> services,
  required String Function(double amount) formatMoney,
}) => showAppBottomSheet<ClaimedService>(
  context: context,
  heightFactor: 0.85,
  builder: (_) =>
      _ServicePickerSheet(services: services, formatMoney: formatMoney),
);

/// APK `AddItems`: quantity (default 1) and amount (default item price) are
/// both editable.
Future<ClaimedItem?> showAddItemSheet({
  required BuildContext context,
  required List<MedicationItem> items,
  required String Function(double amount) formatMoney,
}) => showAppBottomSheet<ClaimedItem>(
  context: context,
  heightFactor: 0.7,
  builder: (_) => _ItemPickerSheet(items: items, formatMoney: formatMoney),
);

class _ServicePickerSheet extends StatefulWidget {
  const _ServicePickerSheet({
    required this.services,
    required this.formatMoney,
  });

  final List<MedicalService> services;
  final String Function(double amount) formatMoney;

  @override
  State<_ServicePickerSheet> createState() => _ServicePickerSheetState();
}

class _ServicePickerSheetState extends State<_ServicePickerSheet> {
  MedicalService? _service;
  final List<ClaimedPackageEntry> _entries = [];
  final List<TextEditingController> _quantityControllers = [];
  final Map<int, String> _quantityMessages = {};

  /// `null` while a package has no edited quantity (APK empty amount).
  double? _amount;

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _disposeControllers() {
    for (final controller in _quantityControllers) {
      controller.dispose();
    }
    _quantityControllers.clear();
  }

  void _select(MedicalService service) {
    setState(() {
      _service = service;
      _disposeControllers();
      _entries.clear();
      _quantityMessages.clear();
      if (!service.isPackage) {
        _amount = service.price;
        return;
      }
      _amount = null;
      for (final sub in service.subServices) {
        _entries.add(_entry(sub, ClaimedPackageEntry.typeService));
      }
      for (final sub in service.subItems) {
        _entries.add(_entry(sub, ClaimedPackageEntry.typeItem));
      }
      for (final entry in _entries) {
        _quantityControllers.add(
          TextEditingController(text: '${entry.quantity}'),
        );
      }
    });
  }

  ClaimedPackageEntry _entry(PackageComponent sub, String type) =>
      ClaimedPackageEntry(
        code: sub.code,
        name: sub.name,
        type: type,
        quantity: 0,
        price: sub.price,
        maxQuantity: sub.maxQuantity,
      );

  void _onQuantityChanged(int index, String text) {
    final service = _service;
    if (service == null) return;
    final requested = int.tryParse(text) ?? 0;
    final rule = text.isEmpty
        ? (quantity: 0, message: null)
        : ClaimFormRules.packageQuantity(
            packageType: service.packageType,
            requested: requested,
            maxQuantity: _entries[index].maxQuantity,
          );
    setState(() {
      _entries[index].quantity = rule.quantity;
      if (rule.message == null) {
        _quantityMessages.remove(index);
      } else {
        _quantityMessages[index] =
            '${context.tr(rule.message!)} ${_entries[index].maxQuantity}';
        _quantityControllers[index].text = '${rule.quantity}';
      }
      _amount = _entries.fold<double>(0, (sum, entry) => sum + entry.total);
    });
  }

  void _add() {
    final service = _service;
    final amount = _amount;
    if (service == null || amount == null) return;
    Navigator.pop(
      context,
      ClaimedService(
        service: service,
        quantity: 1,
        price: amount,
        packageEntries: List.of(_entries),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    return AppSheetContent(
      title: Text(context.tr('Add Medical Service')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppAutocompleteField<MedicalService>(
            options: widget.services,
            // List entries as soon as the field is focused (scroll for
            // more); typing narrows them. Every match is listed.
            minSearchLength: 0,
            maxResults: null,
            labelText: context.tr('Medical Service'),
            hintText: context.tr('Type a service name or code'),
            prefixIcon: const Icon(Icons.medical_services_outlined),
            displayStringForOption: (value) => '${value.code} — ${value.name}',
            searchStringForOption: (value) => '${value.code} ${value.name}',
            onSelected: _select,
          ),
          if (service != null) ...[
            const SizedBox(height: 12),
            AppTextField(
              key: ValueKey('name-${service.code}'),
              initialValue: service.name,
              readOnly: true,
              labelText: context.tr('Name'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AppTextField(
                    key: ValueKey('qty-${service.code}'),
                    initialValue: '1',
                    readOnly: true,
                    labelText: context.tr('Quantity'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppTextField(
                    key: ValueKey('amount-${service.code}-$_amount'),
                    initialValue: _amount == null
                        ? ''
                        : widget.formatMoney(_amount!),
                    readOnly: true,
                    labelText: context.tr('Amount'),
                  ),
                ),
              ],
            ),
          ],
          if (_entries.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              context.tr('Sub-Services & Items'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (var index = 0; index < _entries.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        '${_entries[index].code} — ${_entries[index].name}\n'
                        '${widget.formatMoney(double.tryParse(_entries[index].price) ?? 0)}',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: AppTextField(
                        controller: _quantityControllers[index],
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration(
                          labelText: context.tr('Quantity'),
                          errorText: _quantityMessages[index],
                          errorMaxLines: 3,
                        ),
                        onChanged: (text) => _onQuantityChanged(index, text),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
      actions: [
        AppButton(
          variant: AppButtonVariant.text,
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        AppButton(
          variant: AppButtonVariant.primary,
          onPressed: service == null || _amount == null ? null : _add,
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

class _ItemPickerSheet extends StatefulWidget {
  const _ItemPickerSheet({required this.items, required this.formatMoney});

  final List<MedicationItem> items;
  final String Function(double amount) formatMoney;

  @override
  State<_ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends State<_ItemPickerSheet> {
  MedicationItem? _item;
  final _quantity = TextEditingController();
  final _amount = TextEditingController();

  @override
  void initState() {
    super.initState();
    _quantity.addListener(_refresh);
    _amount.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _quantity.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _select(MedicationItem item) {
    setState(() {
      _item = item;
      _quantity.text = '1';
      _amount.text = _plain(item.price);
    });
  }

  static String _plain(double value) =>
      value == value.roundToDouble() ? '${value.toInt()}' : '$value';

  bool get _canAdd =>
      _item != null &&
      _quantity.text.trim().isNotEmpty &&
      _amount.text.trim().isNotEmpty &&
      double.tryParse(_amount.text.trim()) != null;

  void _add() {
    final item = _item;
    if (item == null || !_canAdd) return;
    Navigator.pop(
      context,
      ClaimedItem(
        item: item,
        quantity: int.tryParse(_quantity.text.trim()) ?? 1,
        price: double.parse(_amount.text.trim()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppSheetContent(
      title: Text(context.tr('Add Medication / Item')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppAutocompleteField<MedicationItem>(
            options: widget.items,
            // List entries as soon as the field is focused (scroll for
            // more); typing narrows them. Every match is listed.
            minSearchLength: 0,
            maxResults: null,
            labelText: context.tr('Medication / Item'),
            hintText: context.tr('Type an item name or code'),
            prefixIcon: const Icon(Icons.medication_outlined),
            displayStringForOption: (item) =>
                '${item.code} — ${item.name} (${widget.formatMoney(item.price)})',
            searchStringForOption: (item) => '${item.code} ${item.name}',
            onSelected: _select,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: _quantity,
                  enabled: _item != null,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  labelText: context.tr('Quantity'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppTextField(
                  controller: _amount,
                  enabled: _item != null,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  labelText: context.tr('Amount'),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        AppButton(
          variant: AppButtonVariant.text,
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        AppButton(
          variant: AppButtonVariant.primary,
          onPressed: _canAdd ? _add : null,
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}
