import 'package:openimis_claim_policy_app/data/remote/json_read.dart';

/// Service package type as downloaded by the APK (`packagetype`).
/// `S` is a simple service; `F` and `P` carry sub-services / sub-items.
abstract final class ServicePackageType {
  static const simple = 'S';

  /// Each component quantity may go from 0 up to its maximum.
  static const flexible = 'F';

  /// Each component quantity must be 0 or exactly its maximum.
  static const package = 'P';
}

/// A sub-service or sub-item attached to a package service
/// (`serviceserviceSet` / `servicesLinked` in `GetServices`).
class PackageComponent {
  const PackageComponent({
    this.id,
    required this.code,
    required this.name,
    required this.maxQuantity,
    required this.price,
  });

  final String? id;
  final String code;
  final String name;

  /// `qtyProvided` of the package definition (APK `QtyMax`).
  final int maxQuantity;

  /// `priceAsked` of the package definition, kept as text like the APK.
  final String price;

  factory PackageComponent.fromJson(Map<String, dynamic> json) =>
      PackageComponent(
        id: jsonString(json['id']),
        code: jsonString(json['code']) ?? '',
        name: jsonString(json['name']) ?? '',
        maxQuantity: jsonInt(json['maxQuantity']) ?? 0,
        price: jsonString(json['price']) ?? '0',
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'maxQuantity': maxQuantity,
    'price': price,
  };
}

class MedicalService {
  final String? id;
  final String code;
  final String name;
  final double price;
  final String? category;
  final String? programCode;

  /// `program.idProgram`; the APK filters services by programme id.
  final String? programId;
  final String packageType;
  final List<PackageComponent> subServices;
  final List<PackageComponent> subItems;

  const MedicalService({
    this.id,
    required this.code,
    required this.name,
    required this.price,
    this.category,
    this.programCode,
    this.programId,
    this.packageType = ServicePackageType.simple,
    this.subServices = const [],
    this.subItems = const [],
  });

  bool get isPackage => packageType != ServicePackageType.simple;

  factory MedicalService.fromJson(Map<String, dynamic> json) {
    return MedicalService(
      id: jsonString(json['id']),
      code: jsonString(json['code']) ?? '',
      name: jsonString(json['name']) ?? '',
      price: jsonDouble(json['price']) ?? 0,
      category: jsonString(json['category']),
      programCode: _programCode(json['program'] ?? json['programCode']),
      programId: jsonString(json['programId']) ?? _programId(json['program']),
      packageType:
          jsonString(json['packageType'] ?? json['packagetype']) ??
          ServicePackageType.simple,
      subServices: jsonMapList(
        json['subServices'],
      ).map(PackageComponent.fromJson).toList(growable: false),
      subItems: jsonMapList(
        json['subItems'],
      ).map(PackageComponent.fromJson).toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'price': price,
    'category': category,
    'programCode': programCode,
    'programId': programId,
    'packageType': packageType,
    if (subServices.isNotEmpty)
      'subServices': subServices.map((value) => value.toJson()).toList(),
    if (subItems.isNotEmpty)
      'subItems': subItems.map((value) => value.toJson()).toList(),
  };
}

/// One sub-service (`type == 'S'`) or sub-item (`type == 'I'`) line of a
/// claimed package, stored like the APK `SubServicesItems` JSON.
class ClaimedPackageEntry {
  ClaimedPackageEntry({
    required this.code,
    required this.type,
    required this.quantity,
    required this.price,
    this.name = '',
    this.maxQuantity = 0,
  });

  static const typeService = 'S';
  static const typeItem = 'I';

  final String code;
  final String name;
  final String type;
  int quantity;
  final String price;
  final int maxQuantity;

  double get total => quantity * (double.tryParse(price) ?? 0);

  /// APK `SubServicesItems` element shape.
  Map<String, dynamic> toJson() => {
    'Code': code,
    'Name': name,
    'Quantity': '$quantity',
    'Price': price,
    'Type': type,
    'QtyMax': '$maxQuantity',
  };

  factory ClaimedPackageEntry.fromJson(Map<String, dynamic> json) =>
      ClaimedPackageEntry(
        code: jsonString(json['Code']) ?? '',
        name: jsonString(json['Name']) ?? '',
        type: jsonString(json['Type']) ?? typeService,
        quantity: jsonInt(json['Quantity']) ?? 0,
        price: jsonString(json['Price']) ?? '0',
        maxQuantity: jsonInt(json['QtyMax']) ?? 0,
      );
}

class ClaimedService {
  final MedicalService service;
  int quantity;
  double price;

  /// Sub-services and sub-items for package services (empty for `S`).
  final List<ClaimedPackageEntry> packageEntries;

  ClaimedService({
    required this.service,
    this.quantity = 1,
    double? price,
    this.packageEntries = const [],
  }) : price = price ?? service.price;

  double get total => quantity * price;

  String get packageType => service.packageType;

  Iterable<ClaimedPackageEntry> get subServices => packageEntries.where(
    (entry) => entry.type == ClaimedPackageEntry.typeService,
  );

  Iterable<ClaimedPackageEntry> get subItems => packageEntries.where(
    (entry) => entry.type == ClaimedPackageEntry.typeItem,
  );

  factory ClaimedService.fromJson(Map<String, dynamic> json) {
    final price = jsonDouble(json['price']);
    return ClaimedService(
      service: MedicalService(
        id: jsonString(json['serviceId']),
        code: jsonString(json['serviceCode']) ?? '',
        name: jsonString(json['serviceName']) ?? '',
        price: price ?? 0,
        programCode: jsonString(json['programCode']),
        programId: jsonString(json['programId']),
        packageType:
            jsonString(json['packageType']) ?? ServicePackageType.simple,
      ),
      quantity: jsonInt(json['quantity']) ?? 1,
      price: price,
      packageEntries: jsonMapList(
        json['subServicesItems'],
      ).map(ClaimedPackageEntry.fromJson).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'serviceId': service.id,
    'serviceCode': service.code,
    'serviceName': service.name,
    'programCode': service.programCode,
    'programId': service.programId,
    'packageType': service.packageType,
    'quantity': quantity,
    'price': price,
    'total': total,
    if (packageEntries.isNotEmpty)
      'subServicesItems': packageEntries
          .map((entry) => entry.toJson())
          .toList(),
  };
}

class MedicationItem {
  final String? id;
  final String code;
  final String name;
  final double price;
  final String? unit;
  final String? programCode;

  /// `program.idProgram`; the APK filters items by programme id.
  final String? programId;

  const MedicationItem({
    this.id,
    required this.code,
    required this.name,
    required this.price,
    this.unit,
    this.programCode,
    this.programId,
  });

  factory MedicationItem.fromJson(Map<String, dynamic> json) {
    return MedicationItem(
      id: jsonString(json['id']),
      code: jsonString(json['code']) ?? '',
      name: jsonString(json['name']) ?? '',
      price: jsonDouble(json['price']) ?? 0,
      unit: jsonString(json['unit']),
      programCode: _programCode(json['program'] ?? json['programCode']),
      programId: jsonString(json['programId']) ?? _programId(json['program']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'price': price,
    'unit': unit,
    'programCode': programCode,
    'programId': programId,
  };
}

String? _programCode(dynamic value) {
  if (value is Map) return jsonString(value['code']);
  return jsonString(value);
}

String? _programId(dynamic value) {
  if (value is Map) return jsonString(value['idProgram']);
  return null;
}

class ClaimedItem {
  final MedicationItem item;
  int quantity;
  double price;

  ClaimedItem({required this.item, this.quantity = 1, double? price})
    : price = price ?? item.price;

  double get total => quantity * price;

  factory ClaimedItem.fromJson(Map<String, dynamic> json) {
    final price = jsonDouble(json['price']);
    return ClaimedItem(
      item: MedicationItem(
        id: jsonString(json['itemId']),
        code: jsonString(json['itemCode']) ?? '',
        name: jsonString(json['itemName']) ?? '',
        price: price ?? 0,
        programCode: jsonString(json['programCode']),
        programId: jsonString(json['programId']),
      ),
      quantity: jsonInt(json['quantity']) ?? 1,
      price: price,
    );
  }

  Map<String, dynamic> toJson() => {
    'itemId': item.id,
    'itemCode': item.code,
    'itemName': item.name,
    'programCode': item.programCode,
    'programId': item.programId,
    'quantity': quantity,
    'price': price,
    'total': total,
  };
}
