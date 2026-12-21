// Shared download fakes: HTTP routes, fixtures and DSHDLT01 patches.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dsh_app/update/update_http.dart';

String fixture(String name) => File('test/update/fixtures/$name').readAsStringSync();

typedef Route = FutureOr<UpdateHttpResponse> Function(Uri url, Map<String, String> headers);

/// Unknown URLs fail like an unreachable host.
class FakeHttp implements UpdateHttp {
  FakeHttp([Map<String, Route>? routes]) : routes = routes ?? {};

  final Map<String, Route> routes;
  final requests = <(Uri, Map<String, String>)>[];

  List<String> get urls => [for (final (url, _) in requests) url.toString()];

  @override
  Future<UpdateHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    requests.add((url, headers));
    final route = routes[url.toString()];
    if (route == null) throw SocketException('unreachable: ${url.host}');
    return route(url, headers);
  }
}

UpdateHttpResponse textResponse(String body, {int status = 200, Map<String, String> headers = const {}}) {
  final bytes = utf8.encode(body);
  return UpdateHttpResponse(status: status, headers: headers, contentLength: bytes.length, body: Stream.value(bytes));
}

/// Serves [bytes] honouring `Range: bytes=N-`. [dropAfter] cuts the stream
/// with an error after that many bytes of this response.
Route fileRoute(List<int> bytes, {int? dropAfter, bool ranges = true, void Function(int? start)? onRequest}) {
  return (url, headers) {
    final range = RegExp(r'bytes=(\d+)-').firstMatch(headers['range'] ?? '');
    final start = ranges && range != null ? int.parse(range.group(1)!) : 0;
    onRequest?.call(range == null ? null : start);
    if (start >= bytes.length && start > 0) {
      return UpdateHttpResponse(status: 416, body: const Stream.empty());
    }
    final slice = bytes.sublist(start);
    Stream<List<int>> body() async* {
      const chunk = 4;
      for (var i = 0; i < slice.length; i += chunk) {
        if (dropAfter != null && i >= dropAfter) throw const SocketException('connection reset');
        yield slice.sublist(i, i + chunk > slice.length ? slice.length : i + chunk);
      }
    }

    return UpdateHttpResponse(
      status: start > 0 ? 206 : 200,
      headers: {if (start > 0) 'content-range': 'bytes $start-${bytes.length - 1}/${bytes.length}'},
      contentLength: slice.length,
      body: body(),
    );
  };
}

Uint8List _u64(int value) => (ByteData(8)..setUint64(0, value)).buffer.asUint8List();

/// A DSHDLT01 patch from [base] to [target]: the header, then [ops] as they are.
List<int> deltaPatch(List<int> base, List<int> target, List<List<int>> ops) => [
  ...ascii.encode('DSHDLT01'),
  ...sha256.convert(base).bytes,
  ...sha256.convert(target).bytes,
  ..._u64(target.length),
  for (final op in ops) ...op,
];

List<int> deltaCopy(int offset, int length) => [0x01, ..._u64(offset), ..._u64(length)];
List<int> deltaData(List<int> bytes) => [0x02, ..._u64(bytes.length), ...bytes];
const deltaEnd = [0x00];
