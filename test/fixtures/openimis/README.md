# openIMIS response fixtures

`data` payloads of openIMIS responses, used by `test/unit/contracts/`.
They pin the shape the app parses. When the backend changes a field:

1. Capture a real response from the target server (strip personal data).
2. Replace the fixture here.
3. Run `flutter test test/unit/contracts`, then fix the DTO/mapper the failing
   test points at (`*_dtos.dart`, `insuree_model.dart`, `json_read.dart`).

The current files were written from the documented contract and the existing
repository tests, not captured from a live server. Replace them with real
captures when one is available.
