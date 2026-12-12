import 'package:openimis_claim_policy_app/data/remote/json_read.dart';

class ClaimProgram {
  const ClaimProgram({required this.code, required this.name, this.id});

  /// Programme names the APK treats as Chèque Santé (`ClaimActivity`,
  /// `SynchronizeService`): the claim prefix becomes the cheque number.
  static const chequeSanteNames = {'Cheque Santé', 'Chèque Santé'};

  /// Programme code that shows the PAL `testNumber` / TDR fields.
  static const palCode = 'PAL';

  final String code;
  final String name;

  /// `idProgram`.
  final String? id;

  bool get isChequeSante => chequeSanteNames.contains(name);

  bool get isPal => code == palCode;

  factory ClaimProgram.fromJson(Map<String, dynamic> json) => ClaimProgram(
    id: jsonString(json['idProgram'] ?? json['id']),
    code: jsonString(json['code']) ?? '',
    name: jsonString(json['nameProgram'] ?? json['name']) ?? '',
  );

  Map<String, dynamic> toJson() => {'id': id, 'code': code, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is ClaimProgram && other.code == code && other.id == id;

  @override
  int get hashCode => Object.hash(code, id);
}
