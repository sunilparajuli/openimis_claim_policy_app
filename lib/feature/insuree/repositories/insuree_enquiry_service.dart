import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/feature/insuree/data/local/insuree_enquiry_cache.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/csu_master_data_provider.dart';

final insureeEnquiryServiceProvider = Provider<InsureeEnquiryService>(
  (ref) => InsureeEnquiryService(
    ref.watch(insureeRepositoryProvider),
    ref.watch(insureeEnquiryCacheProvider),
  ),
);

class InsureeEnquiryResult {
  const InsureeEnquiryResult(this.insuree, {required this.offline});

  final Insuree insuree;

  /// Read from the local `tblPolicyInquiry` cache because the server was
  /// unreachable (APK "Offline mode").
  final bool offline;
}

/// APK `Enquire` flow: online `GetInsureeInquire` (+ photo), offline
/// fallback to the local enquiry table.
class InsureeEnquiryService {
  InsureeEnquiryService(this._repository, this._cache);

  final InsureeRepository _repository;
  final InsureeEnquiryCache _cache;

  /// Null means "Member with this Insuree number does not exist".
  Future<InsureeEnquiryResult?> enquire(String chfId) async {
    final Insuree? online;
    try {
      online = await _repository.getInsureeByChfId(chfId);
    } catch (error) {
      if (!isOfflineError(error)) rethrow;
      final cached = await _cache.find(chfId);
      return cached == null
          ? null
          : InsureeEnquiryResult(cached, offline: true);
    }
    if (online == null) return null;

    var insuree = online;
    final photoPath = insuree.photoPath;
    if (insuree.photoBytes == null && photoPath != null) {
      try {
        final bytes = await _repository.downloadPhoto(photoPath);
        if (bytes != null) insuree = insuree.copyWith(photoBytes: bytes);
      } catch (error) {
        // APK: Picasso falls back to the placeholder image.
        debugPrint('[InsureeEnquiry] photo download failed: $error');
      }
    }
    try {
      await _cache.save(insuree);
    } catch (error) {
      debugPrint('[InsureeEnquiry] cache write failed: $error');
    }
    return InsureeEnquiryResult(insuree, offline: false);
  }

  /// The server could not be reached (no network, timeout, DNS failure).
  static bool isOfflineError(Object error) {
    if (error is SocketException) return true;
    if (error is DioException) {
      return error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.error is SocketException;
    }
    if (error is ApiError) {
      if (error.type == ApiErrorType.network ||
          error.type == ApiErrorType.timeout) {
        return true;
      }
      final inner = error.error;
      return inner is Object && inner is! ApiError && isOfflineError(inner);
    }
    return false;
  }
}

/// Enquiry balance lines hidden by master-data `controls` (APK
/// `getSpecificControl(field) == "N"` / `getAdjustability(field) == "N"`).
final enquiryHiddenFieldsProvider = Provider<Set<String>>((ref) {
  final data = ref.watch(csuMasterDataProvider).value?.data;
  if (data == null) return const {};
  final hidden = <String>{};
  for (final record in data.records('controls')) {
    String? read(List<String> keys) {
      for (final entry in record.values.entries) {
        if (keys.contains(entry.key.toLowerCase())) {
          return entry.value?.toString().trim();
        }
      }
      return null;
    }

    final field = read(const ['fieldname', 'field_name', 'name']);
    final adjustability = read(const ['adjustibility', 'adjustability']);
    if (field != null && adjustability?.toUpperCase() == 'N') {
      hidden.add(field);
    }
  }
  return Set.unmodifiable(hidden);
});
