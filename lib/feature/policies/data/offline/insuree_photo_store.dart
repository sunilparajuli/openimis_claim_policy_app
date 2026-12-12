import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Keeps queued insuree photos as files instead of base64 inside the SQLite
/// payload. Android cannot read a row larger than about 2 MB, so a family
/// with several inline photos would make the whole offline queue unreadable.
class InsureePhotoStore {
  InsureePhotoStore({Future<Directory?> Function()? root})
    : _root = root ?? _defaultRoot;

  static final instance = InsureePhotoStore();

  final Future<Directory?> Function() _root;

  static Future<Directory?> _defaultRoot() async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      return Directory(p.join(documents.path, 'insuree_photos'));
    } catch (error) {
      // No file system (unit tests, unsupported platform): keep photos inline.
      debugPrint('[InsureePhotoStore] storage unavailable: $error');
      return null;
    }
  }

  /// Moves an inline photo to `<root>/<enrollmentId>/<slot>.jpg` and returns
  /// the draft pointing at that file. Drafts without an inline photo, or with
  /// no available storage, are returned unchanged.
  Future<PolicyInsureeDraft> externalize(
    String enrollmentId,
    String slot,
    PolicyInsureeDraft draft,
  ) async {
    final data = draft.photoBase64;
    if (data == null || data.isEmpty) return draft;
    final root = await _root();
    if (root == null) return draft;
    final directory = Directory(p.join(root.path, _safe(enrollmentId)));
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, '${_safe(slot)}.jpg'));
    await file.writeAsBytes(base64Decode(data), flush: true);
    return draft.withPhoto(path: file.path);
  }

  /// Loads a file-backed photo back into base64 right before upload. A
  /// missing file drops the photo rather than blocking the whole enrolment.
  Future<PolicyInsureeDraft> inline(PolicyInsureeDraft draft) async {
    final path = draft.photoPath;
    if (path == null || path.isEmpty || draft.photoBase64 != null) {
      return draft;
    }
    final file = File(path);
    if (!await file.exists()) {
      debugPrint('[InsureePhotoStore] photo file missing: $path');
      return draft.withPhoto();
    }
    return draft.withPhoto(
      base64: base64Encode(await file.readAsBytes()),
      path: path,
    );
  }

  /// Removes every photo file of an enrolment once it is synchronized.
  Future<void> deleteEnrollment(String enrollmentId) async {
    final root = await _root();
    if (root == null) return;
    final directory = Directory(p.join(root.path, _safe(enrollmentId)));
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
}
