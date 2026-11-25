import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:openimis_claim_policy_app/data/remote/api/api_endpoints.dart';
import 'package:openimis_claim_policy_app/data/remote/api/providers/http_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/graphql_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/insuree/data/insuree_queries.dart';
import 'package:openimis_claim_policy_app/feature/insuree/data/remote/insuree_dtos.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'insuree_repository.g.dart';

@riverpod
InsureeRepository insureeRepository(Ref ref) {
  final gql = ref.watch(graphQLServiceProvider);
  return InsureeRepository(gql, ref.watch(httpServiceProvider));
}

class InsureeRepository {
  final NativeGraphQLService _gql;
  final HttpService? _http;

  InsureeRepository(this._gql, [this._http]);

  /// APK `GetInsureeInquire`: insuree, photo and policies with product
  /// limits. Returns null when the server knows no insuree with [chfId].
  Future<Insuree?> getInsureeByChfId(String chfId) async {
    final data = await _gql.query(
      InsureeQueries.inquire,
      variables: {'chfId': chfId},
    );
    return InsureeInquireDto.fromResponse(data)?.toModel();
  }

  /// `GET Images/Updated/{file}`; [photoPath] is `Insuree.photoPath`.
  Future<Uint8List?> downloadPhoto(String photoPath) async {
    final http = _http;
    if (http == null) return null;
    final response = await http.get<List<int>>(
      ApiEndpoints.insureePhoto(photoPath),
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = response.data;
    return bytes == null || bytes.isEmpty ? null : Uint8List.fromList(bytes);
  }
}
