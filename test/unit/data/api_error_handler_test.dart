import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error_handler.dart';

DioException _badResponse(int status, Object? data) {
  final options = RequestOptions(path: 'api/graphql');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: options, statusCode: status, data: data),
  );
}

void main() {
  test('keeps the GraphQL error message of a 400 response', () {
    final error = ApiErrorHandler.handleError(
      _badResponse(400, {
        'errors': [
          {
            'message':
                'Variable "\$input" got invalid value; Field '
                '"serviceServiceSet" is not defined by type '
                'ClaimServiceInputType.',
          },
        ],
      }),
    );
    expect(error.type, ApiErrorType.client);
    expect(error.statusCode, 400);
    expect(error.message, contains('serviceServiceSet'));
  });

  test('falls back to message / error keys and a generic text', () {
    expect(
      ApiErrorHandler.handleError(
        _badResponse(400, {'message': 'Bad'}),
      ).message,
      'Bad',
    );
    expect(
      ApiErrorHandler.handleError(_badResponse(400, {'error': 'Nope'})).message,
      'Nope',
    );
    expect(
      ApiErrorHandler.handleError(
        _badResponse(400, {
          'message': {'nested': true},
        }),
      ).message,
      'Request failed',
    );
  });
}
