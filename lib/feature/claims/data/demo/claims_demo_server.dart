import 'dart:convert';

/// In-memory answers to the claims GraphQL operations, used in demo mode by
/// `OpenImisMockInterceptor`. Shapes follow `ClaimQueries` (APK documents),
/// including relay base64 ids and `offset` paging, so the demo exercises the
/// same mappers as production.
///
/// Returns the GraphQL `data` object, or `null` for non-claims operations.
Map<String, dynamic>? claimsDemoGraphQLData(
  String document,
  Map<dynamic, dynamic>? variables,
) {
  final name = RegExp(
    r'^\s*(?:query|mutation)\s+(\w+)',
  ).firstMatch(document)?.group(1);
  final vars = variables ?? const {};
  final offset = int.tryParse('${vars['offset'] ?? 0}') ?? 0;
  return switch (name) {
    'GetControls' => _controls,
    'GetClaimAdmins' => _claimAdmins(offset),
    'GetHealthFacility' => _healthFacilities(offset),
    'ClaimDiagnoses' => _page('diagnoses', _diagnoses, offset),
    'ClaimPrograms' => {
      'program': {'edges': _edges(_programs)},
    },
    'GetServices' => _page('medicalServices', _services, offset),
    'GetMedications' => _page('medicalItems', _items, offset),
    'ClaimMobileSetup' => _paymentList('${vars['code'] ?? _adminCode}'),
    'ClaimInsuree' => {
      'insurees': {
        'edges': '${vars['chfId'] ?? ''}'.isEmpty
            ? const []
            : [
                {
                  'node': {
                    'id': _relay('InsureeGQLType', 501),
                    'chfId': '${vars['chfId']}',
                    'lastName': 'Demo',
                    'otherNames': 'Insuree',
                  },
                },
              ],
      },
    },
    'ValidateClaimCode' => {'validateClaimCode': true},
    'ChequeImportLine' => _chequeLines('${vars['chequeImportLineCode'] ?? ''}'),
    'CreateMobileClaim' => {
      'createClaim': {'clientMutationId': 'demo-claim', 'internalId': 1},
    },
    'MobileClaimMutationStatus' => {
      'mutationLogs': {
        'edges': [
          {
            'node': {'status': 2, 'error': null},
          },
        ],
      },
    },
    'GetClaims' => _claims,
    _ => null,
  };
}

const _adminCode = 'RHOS0011';
const _pageSize = 100;

String _relay(String type, int id) => base64.encode(utf8.encode('$type:$id'));

List<Map<String, dynamic>> _edges(Iterable<Map<String, dynamic>> nodes) => [
  for (final node in nodes) {'node': node},
];

Map<String, dynamic> _page(
  String field,
  List<Map<String, dynamic>> all,
  int offset,
) {
  final start = offset.clamp(0, all.length);
  final end = (start + _pageSize).clamp(0, all.length);
  return {
    field: {
      'pageInfo': {'hasNextPage': end < all.length},
      'edges': _edges(all.sublist(start, end)),
    },
  };
}

const _controls = {
  'control': {
    'edges': [
      {
        'node': {
          'name': 'ClaimAdministrator',
          'usage': 'Claim',
          'adjustability': 'M',
        },
      },
      {
        'node': {'name': 'GuaranteeNo', 'usage': 'Claim', 'adjustability': 'N'},
      },
    ],
  },
};

Map<String, dynamic> _programSet(List<int> ids) => {
  'edges': [
    for (final id in ids)
      {
        'node': {'idProgram': '$id'},
      },
  ],
};

Map<String, dynamic> _claimAdmins(int offset) {
  final admins = [
    {
      'id': _relay('ClaimAdminGQLType', 41),
      'code': _adminCode,
      'lastName': 'Lawrence',
      'otherNames': 'Rijo',
      'healthFacility': {
        'id': _relay('HealthFacilityGQLType', 31),
        'code': 'RAHOS001',
      },
      'userSet': {
        'edges': [
          {
            'node': {
              'iUser': {
                'programSet': _programSet(const [1, 2, 3, 4]),
              },
            },
          },
        ],
      },
    },
  ];
  return _page('claimAdmins', admins, offset);
}

Map<String, dynamic> _healthFacilities(int offset) =>
    _page('healthFacilities', [
      {
        'id': _relay('HealthFacilityGQLType', 31),
        'code': 'RAHOS001',
        'program': _programSet(const [1, 2, 3, 4]),
      },
    ], offset);

final _programs = <Map<String, dynamic>>[
  {'idProgram': '1', 'code': 'CSU', 'nameProgram': 'CSU'},
  {'idProgram': '2', 'code': 'CCS', 'nameProgram': 'Chèque Santé'},
  {'idProgram': '3', 'code': 'VIH', 'nameProgram': 'VIH'},
  {'idProgram': '4', 'code': 'PAL', 'nameProgram': 'Paludisme'},
];

final _diagnoses = <Map<String, dynamic>>[
  {
    'id': _relay('DiagnosisGQLType', 101),
    'code': 'A09',
    'name': 'Infectious gastroenteritis and colitis',
  },
  {
    'id': _relay('DiagnosisGQLType', 102),
    'code': 'B50.9',
    'name': 'Plasmodium falciparum malaria',
  },
  for (var index = 0; index < 148; index++)
    {
      'id': _relay('DiagnosisGQLType', 200 + index),
      'code': 'Z${index.toString().padLeft(3, '0')}',
      'name': 'Demo diagnosis $index',
    },
];

Map<String, dynamic> _program(int id) =>
    _programs.firstWhere((program) => program['idProgram'] == '$id');

final _services = <Map<String, dynamic>>[
  {
    'id': _relay('ServiceGQLType', 1001),
    'code': 'A1',
    'name': 'Consultation',
    'packagetype': 'S',
    'type': 'C',
    'price': '999.00',
    'program': _program(1),
    'serviceserviceSet': const [],
    'servicesLinked': const [],
  },
  {
    'id': _relay('ServiceGQLType', 1002),
    'code': 'PKG01',
    'name': 'Accouchement (forfait)',
    'packagetype': 'P',
    'type': 'C',
    'price': '0.00',
    'program': _program(1),
    'serviceserviceSet': [
      {
        'service': {
          'id': _relay('ServiceGQLType', 1001),
          'code': 'A1',
          'name': 'Consultation',
        },
        'qtyProvided': 1,
        'priceAsked': '1500.00',
      },
    ],
    'servicesLinked': [
      {
        'item': {
          'id': _relay('ItemGQLType', 2001),
          'code': '0176',
          'name': 'Oral Rehydration Salts',
        },
        'qtyProvided': 2,
        'priceAsked': '250.00',
      },
    ],
  },
  {
    'id': _relay('ServiceGQLType', 1003),
    'code': 'FLX01',
    'name': 'Bilan paludisme',
    'packagetype': 'F',
    'type': 'C',
    'price': '0.00',
    'program': _program(4),
    'serviceserviceSet': [
      {
        'service': {
          'id': _relay('ServiceGQLType', 1004),
          'code': 'TDR',
          'name': 'Test de diagnostic rapide',
        },
        'qtyProvided': 3,
        'priceAsked': '500.00',
      },
    ],
    'servicesLinked': const [],
  },
  {
    'id': _relay('ServiceGQLType', 99001),
    'code': 'SHARED-CCS',
    'name': 'Shared Chèque Santé service',
    'packagetype': 'S',
    'type': 'C',
    'price': '25.00',
    'program': _program(2),
    'serviceserviceSet': const [],
    'servicesLinked': const [],
  },
  for (var index = 0; index < 246; index++)
    {
      'id': _relay('ServiceGQLType', 5000 + index),
      'code': 'SRV-${index.toString().padLeft(5, '0')}',
      'name': 'Medical service $index',
      'packagetype': 'S',
      'type': 'C',
      'price': '${(index % 100) + 1}.00',
      'program': _program(index % 4 + 1),
      'serviceserviceSet': const [],
      'servicesLinked': const [],
    },
];

final _items = <Map<String, dynamic>>[
  {
    'id': _relay('ItemGQLType', 2001),
    'code': '0176',
    'name': 'Oral Rehydration Salts',
    'type': 'D',
    'price': '2.50',
    'program': {'idProgram': '1'},
  },
  {
    'id': _relay('ItemGQLType', 99002),
    'code': 'SHARED-ITEM-CCS',
    'name': 'Shared Chèque Santé item',
    'type': 'D',
    'price': '3.00',
    'program': {'idProgram': '2'},
  },
  for (var index = 0; index < 148; index++)
    {
      'id': _relay('ItemGQLType', 6000 + index),
      'code': 'ITM-${index.toString().padLeft(5, '0')}',
      'name': 'Medical item $index',
      'type': 'D',
      'price': '${(index % 100)}.50',
      'program': {'idProgram': '${index % 4 + 1}'},
    },
];

Map<String, dynamic> _paymentList(String code) => {
  'claimAdmins': {
    'edges': code != _adminCode
        ? const []
        : [
            {
              'node': {
                'id': _relay('ClaimAdminGQLType', 41),
                'code': code,
                'healthFacility': {
                  'id': _relay('HealthFacilityGQLType', 31),
                  'code': 'RAHOS001',
                  'name': 'Rapta District Hospital',
                  'servicesPricelist': {
                    'details': {
                      'edges': [
                        {
                          'node': {
                            'service': {
                              'code': 'A1',
                              'name': 'Consultation',
                              'price': '15.00',
                              'program': {'idProgram': '1'},
                            },
                          },
                        },
                      ],
                    },
                  },
                  'itemsPricelist': {
                    'details': {'edges': const []},
                  },
                },
              },
            },
          ],
  },
};

/// Cheque numbers starting with `NEW` are unused, `X` are unknown.
Map<String, dynamic> _chequeLines(String code) => {
  'chequeimportline': {
    'edges': code.isEmpty || code.startsWith('X')
        ? const []
        : [
            {
              'node': {
                'chequeImportLineCode': code,
                'chequeImportLineStatus': code.startsWith('NEW')
                    ? 'New'
                    : 'Used',
              },
            },
          ],
  },
};

const _claims = {
  'claims': {
    'totalCount': 2,
    'edges': [
      {
        'node': {
          'uuid': 'b7c0b2c4-6b5d-4f15-9d64-0c1d3a1f0001',
          'code': 'RAHOS001.2026.CSU.0001',
          'healthFacility': {
            'code': 'RAHOS001',
            'name': 'Rapta District Hospital',
          },
          'program': {'idProgram': '1', 'nameProgram': 'CSU', 'code': 'CSU'},
          'insuree': {
            'chfId': '120902348063480',
            'lastName': 'Demo',
            'otherNames': 'Insuree',
          },
          'icd': {'name': 'Infectious gastroenteritis and colitis'},
          'icd1': null,
          'icd2': null,
          'icd3': null,
          'icd4': null,
          'dateClaimed': '2026-10-08',
          'dateFrom': '2026-10-07',
          'dateTo': '2026-10-08',
          'visitType': 'O',
          'status': 4,
          'claimed': '1004.00',
          'approved': '1004.00',
          'adjustment': null,
          'explanation': null,
          'guaranteeId': null,
          'services': [
            {
              'qtyProvided': '1.00',
              'qtyApproved': '1.00',
              'priceAdjusted': null,
              'priceValuated': '999.00',
              'explanation': null,
              'justification': null,
              'service': {
                'code': 'A1',
                'name': 'Consultation',
                'price': '999.00',
                'packagetype': 'S',
              },
            },
          ],
          'items': [
            {
              'qtyProvided': '2.00',
              'qtyApproved': null,
              'priceAdjusted': null,
              'priceValuated': null,
              'explanation': null,
              'justification': null,
              'item': {
                'code': '0176',
                'name': 'Oral Rehydration Salts',
                'price': '2.50',
              },
            },
          ],
        },
      },
      {
        'node': {
          'uuid': 'b7c0b2c4-6b5d-4f15-9d64-0c1d3a1f0002',
          'code': 'RAHOS001.2026.CSU.0002',
          'healthFacility': {
            'code': 'RAHOS001',
            'name': 'Rapta District Hospital',
          },
          'program': {'idProgram': '1', 'nameProgram': 'CSU', 'code': 'CSU'},
          'insuree': {
            'chfId': '120902348063481',
            'lastName': 'Demo',
            'otherNames': 'Rejected',
          },
          'icd': {'name': 'Plasmodium falciparum malaria'},
          'icd1': null,
          'icd2': null,
          'icd3': null,
          'icd4': null,
          'dateClaimed': '2026-10-01',
          'dateFrom': '2026-10-01',
          'dateTo': '2026-10-01',
          'visitType': 'E',
          'status': 1,
          'claimed': '999.00',
          'approved': null,
          'adjustment': null,
          'explanation': 'Rejected by medical officer',
          'guaranteeId': null,
          'services': [
            {
              'qtyProvided': '1.00',
              'qtyApproved': null,
              'priceAdjusted': null,
              'priceValuated': null,
              'explanation': null,
              'justification': null,
              'service': {
                'code': 'A1',
                'name': 'Consultation',
                'price': '999.00',
                'packagetype': 'S',
              },
            },
          ],
          'items': [],
        },
      },
    ],
  },
};
