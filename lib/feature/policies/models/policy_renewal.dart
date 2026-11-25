/// Renewal reminder from `GetRenewals` (`policyRenewals`).
class PolicyRenewal {
  const PolicyRenewal({
    required this.id,
    required this.uuid,
    required this.chfId,
    this.policyId,
    this.officerId,
    this.officerCode,
    this.lastName,
    this.otherNames,
    this.productCode,
    this.productName,
    this.villageName,
    this.renewalPromptDate,
    this.phone,
  });

  final int id;
  final String uuid;
  final int? policyId;
  final int? officerId;
  final String? officerCode;
  final String chfId;
  final String? lastName;
  final String? otherNames;
  final String? productCode;
  final String? productName;
  final String? villageName;
  final DateTime? renewalPromptDate;
  final String? phone;

  /// APK list label `LastName + " " + OtherNames`.
  String get fullName => '${lastName ?? ''} ${otherNames ?? ''}'.trim();
}

/// A renewal form saved on the device (APK `RenewalJSON_*.json`), uploaded by
/// synchronization as `deletePolicyRenewals`.
class OfflinePolicyRenewal {
  const OfflinePolicyRenewal({
    required this.id,
    required this.renewalId,
    required this.renewalUuid,
    required this.officerCode,
    required this.chfId,
    required this.receiptNo,
    required this.productCode,
    required this.amount,
    required this.date,
    required this.createdAt,
    this.discontinue = false,
    this.payerId,
  });

  final String id;

  /// 0 for an unlisted renewal.
  final int renewalId;
  final String renewalUuid;
  final String officerCode;
  final String chfId;
  final String receiptNo;
  final String productCode;
  final String amount;
  final DateTime date;
  final bool discontinue;
  final int? payerId;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'RenewalId': renewalId,
    'RenewalUUID': renewalUuid,
    'Officer': officerCode,
    'CHFID': chfId,
    'ReceiptNo': receiptNo,
    'ProductCode': productCode,
    'Amount': amount,
    'Date': date.toIso8601String(),
    'Discontinue': discontinue,
    'PayerId': payerId,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  factory OfflinePolicyRenewal.fromJson(Map<String, dynamic> json) =>
      OfflinePolicyRenewal(
        id: json['id'].toString(),
        renewalId: int.tryParse(json['RenewalId']?.toString() ?? '') ?? 0,
        renewalUuid: json['RenewalUUID']?.toString() ?? '',
        officerCode: json['Officer']?.toString() ?? '',
        chfId: json['CHFID']?.toString() ?? '',
        receiptNo: json['ReceiptNo']?.toString() ?? '',
        productCode: json['ProductCode']?.toString() ?? '',
        amount: json['Amount']?.toString() ?? '',
        date:
            DateTime.tryParse(json['Date']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        discontinue: json['Discontinue'] == true,
        payerId: int.tryParse(json['PayerId']?.toString() ?? ''),
        createdAt:
            DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}
