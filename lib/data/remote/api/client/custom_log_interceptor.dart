import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Debug logger for API traffic. Never prints credentials, and summarises
/// binary or large bodies instead of dumping them (a master-data ZIP is
/// several MB, printed as a list of numbers).
class CustomLoggerInterceptor implements Interceptor {
  static const _maxBodyChars = 2000;
  static const _sensitiveHeaders = {
    'authorization',
    'cookie',
    'set-cookie',
    'api-key',
  };

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    debugPrint('API.................... onError()');
    debugPrint('Error Url: ${err.requestOptions.uri}');
    debugPrint('Error trace: ${err.stackTrace}');
    debugPrint('Response Error: ${describeBody(err.response?.data)}');
    return handler.next(err);
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    debugPrint('API.................... onRequest() - Sending network request');
    debugPrint('URL: ${options.baseUrl}${options.path}');
    debugPrint('Headers: ${redactHeaders(options.headers)}');
    debugPrint('Query paramters: ${options.queryParameters}');
    return handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    debugPrint(
      'API.................... onResponse() - Got response - RESPONSE:'
      'Status Code: ${response.statusCode}'
      'URL: ${response.requestOptions.baseUrl}${response.requestOptions.path} \n'
      'Response Data: ${describeBody(response.data)}',
    );
    return handler.next(response);
  }

  @visibleForTesting
  static Map<String, dynamic> redactHeaders(Map<String, dynamic> headers) => {
    for (final entry in headers.entries)
      entry.key: _sensitiveHeaders.contains(entry.key.toLowerCase())
          ? '<redacted>'
          : entry.value,
  };

  @visibleForTesting
  static String describeBody(Object? data) {
    if (data is List<int>) {
      final isZip = data.length >= 2 && data[0] == 0x50 && data[1] == 0x4B;
      return '<${isZip ? 'ZIP' : 'binary'} ${data.length} bytes>';
    }
    final text = '$data';
    if (text.length <= _maxBodyChars) return text;
    return '${text.substring(0, _maxBodyChars)}… '
        '<${text.length - _maxBodyChars} more chars>';
  }
}
