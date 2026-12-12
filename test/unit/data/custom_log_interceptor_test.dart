import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/client/custom_log_interceptor.dart';

void main() {
  test('redacts credentials in logged headers', () {
    final headers = CustomLoggerInterceptor.redactHeaders({
      'Authorization': 'Bearer secret-token',
      'api-key': 'k',
      'Accept': '*/*',
    });
    expect(headers['Authorization'], '<redacted>');
    expect(headers['api-key'], '<redacted>');
    expect(headers['Accept'], '*/*');
    expect(headers.toString(), isNot(contains('secret-token')));
  });

  test('summarises binary bodies and truncates long text', () {
    expect(
      CustomLoggerInterceptor.describeBody([0x50, 0x4B, 3, 4, 20]),
      '<ZIP 5 bytes>',
    );
    expect(CustomLoggerInterceptor.describeBody([1, 2, 3]), '<binary 3 bytes>');
    final long = CustomLoggerInterceptor.describeBody('x' * 5000);
    expect(long.length, lessThan(2100));
    expect(long, endsWith('<3000 more chars>'));
  });
}
