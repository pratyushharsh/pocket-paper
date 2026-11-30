import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/foundation.dart';

// ─────────────────────────────────────────────────────────────────────────────
// IppServer — Minimal IPP (Internet Printing Protocol) server for AirPrint.
//
// AirPrint requires an actual HTTP-based IPP server, not just a Bonjour
// advertisement. This server handles the minimum IPP operations needed:
//
//   0x000B  Get-Printer-Attributes — iPhone probes printer capabilities
//   0x0002  Print-Job              — Receives the actual PDF print data
//   0x000A  Get-Jobs               — Lists active/completed jobs
//   0x0009  Get-Job-Attributes     — Status of a specific job
//   0x0008  Cancel-Job             — Cancel a print job
//
// The IPP protocol runs over HTTP POST with Content-Type: application/ipp.
// The body is: IPP header (8 bytes) + attribute groups + document data.
//
// Reference: RFC 8011 (IPP/2.0), Apple AirPrint Specification
// ─────────────────────────────────────────────────────────────────────────────

/// Callback invoked when a print job's document data arrives.
typedef OnPrintJobReceived =
    void Function(String jobName, String mimeType, Uint8List documentData);

class IppServer {
  HttpServer? _httpServer;
  bool _running = false;

  String printerName;
  String printerModel;
  String printerUri = '';
  int _nextJobId = 1;

  /// Called when a print job document is received.
  OnPrintJobReceived? onPrintJobReceived;

  bool get isRunning => _running;

  IppServer({
    this.printerName = 'Pocket Paper',
    this.printerModel = 'Generic PDF Printer',
  });

  /// Start the IPP HTTP server on [port].
  Future<void> start(int port) async {
    if (_running) await stop();

    try {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _running = true;
      printerUri = 'ipp://0.0.0.0:$port/ipp/print';

      debugPrint('╔══════════════════════════════════════════════════════════');
      debugPrint('║ 🖨️ IPP SERVER (AirPrint)');
      debugPrint('║ Listening on port: $port');
      debugPrint('║ Printer: $printerName');
      debugPrint('║ URI: ipp://\u003chost\u003e:$port/ipp/print');
      debugPrint('╚══════════════════════════════════════════════════════════');

      _httpServer!.listen(
        _handleRequest,
        onError: (error) {
          debugPrint('🖨️ IPP HTTP error: $error');
        },
        onDone: () {
          debugPrint('🖨️ IPP HTTP server closed');
          _running = false;
        },
      );
    } catch (e) {
      debugPrint('🖨️ IPP BIND FAILED on port $port: $e');
      _running = false;
      rethrow;
    }
  }

  /// Stop the IPP server.
  Future<void> stop() async {
    try {
      await _httpServer?.close(force: true);
    } catch (_) {}
    _httpServer = null;
    _running = false;
    debugPrint('🖨️ IPP server stopped');
  }

  // ─── HTTP request handler ─────────────────────────────────────────────

  Future<void> _handleRequest(HttpRequest request) async {
    debugPrint(
      '🖨️ IPP ← ${request.method} ${request.uri} '
      'from ${request.connectionInfo?.remoteAddress.address}',
    );

    try {
      if (request.method == 'POST') {
        final body = await _readRequestBody(request);
        await _handleIppRequest(request, body);
      } else if (request.method == 'GET') {
        // Some clients send GET to check if the server is alive
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<html><body><h1>$printerName</h1>'
          '<p>$printerModel — IPP Printer</p>'
          '<p>Send print jobs to: ipp://${request.headers.host}:${request.connectionInfo?.localPort}/ipp/print</p>'
          '</body></html>',
        );
        await request.response.close();
      } else {
        request.response.statusCode = 405;
        await request.response.close();
      }
    } catch (e) {
      debugPrint('🖨️ IPP request error: $e');
      try {
        request.response.statusCode = 500;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<Uint8List> _readRequestBody(HttpRequest request) async {
    final builder = BytesBuilder();
    await for (final chunk in request) {
      builder.add(chunk);
    }
    return builder.toBytes();
  }

  // ─── IPP protocol handling ────────────────────────────────────────────

  Future<void> _handleIppRequest(HttpRequest request, Uint8List body) async {
    if (body.length < 8) {
      request.response.statusCode = 400;
      await request.response.close();
      return;
    }

    // Parse IPP header
    final versionMajor = body[0];
    final versionMinor = body[1];
    final operationId = (body[2] << 8) | body[3];
    final requestId =
        (body[4] << 24) | (body[5] << 16) | (body[6] << 8) | body[7];

    debugPrint(
      '🖨️ IPP op=0x${operationId.toRadixString(16).padLeft(4, '0')} '
      'ver=$versionMajor.$versionMinor reqId=$requestId',
    );

    // Determine the actual printer URI from the request
    final host = request.headers.host ?? 'localhost';
    final port = request.connectionInfo?.localPort ?? 631;
    printerUri = 'ipp://$host:$port/ipp/print';

    Uint8List response;

    switch (operationId) {
      case 0x000B: // Get-Printer-Attributes
        response = _buildGetPrinterAttributesResponse(requestId, host, port);
        break;
      case 0x0002: // Print-Job
        response = _handlePrintJob(requestId, body, host, port);
        break;
      case 0x000A: // Get-Jobs
        response = _buildGetJobsResponse(requestId);
        break;
      case 0x0009: // Get-Job-Attributes
        response = _buildGetJobAttributesResponse(requestId);
        break;
      case 0x0008: // Cancel-Job
        response = _buildSimpleResponse(requestId, 0x0000); // successful-ok
        break;
      case 0x0003: // Validate-Job
        response = _buildSimpleResponse(requestId, 0x0000); // successful-ok
        break;
      default:
        debugPrint(
          '🖨️ IPP unknown operation: 0x${operationId.toRadixString(16)}',
        );
        response = _buildSimpleResponse(
          requestId,
          0x0501,
        ); // server-error-operation-not-supported
        break;
    }

    request.response.statusCode = 200;
    request.response.headers.set('Content-Type', 'application/ipp');
    request.response.add(response);
    await request.response.close();
  }

  // ─── Get-Printer-Attributes response ──────────────────────────────────

  Uint8List _buildGetPrinterAttributesResponse(
    int requestId,
    String host,
    int port,
  ) {
    final buf = BytesBuilder();

    // IPP header
    buf.addByte(0x02); // version-major: 2
    buf.addByte(0x00); // version-minor: 0
    buf.add([0x00, 0x00]); // status: successful-ok
    buf.add(_encodeInt32(requestId));

    // Operation attributes group (0x01)
    buf.addByte(0x01);
    _addAttribute(buf, 0x47, 'attributes-charset', _encodeString('utf-8'));
    _addAttribute(
      buf,
      0x48,
      'attributes-natural-language',
      _encodeString('en'),
    );

    // Printer attributes group (0x04)
    buf.addByte(0x04);
    _addAttribute(
      buf,
      0x45,
      'printer-uri-supported',
      _encodeString('ipp://$host:$port/ipp/print'),
    );
    _addAttribute(buf, 0x48, 'printer-name', _encodeString(printerName));
    _addAttribute(buf, 0x23, 'printer-state', _encodeInt32(3)); // idle
    _addAttribute(buf, 0x41, 'printer-state-reasons', _encodeString('none'));
    _addAttribute(
      buf,
      0x41,
      'printer-make-and-model',
      _encodeString('Pocket Paper $printerModel'),
    );
    _addAttribute(buf, 0x44, 'printer-info', _encodeString(printerName));
    _addAttribute(buf, 0x44, 'printer-location', _encodeString('Virtual'));
    _addAttribute(
      buf,
      0x46,
      'printer-more-info',
      _encodeString('http://$host:$port/'),
    );

    // Document formats supported
    _addAttribute(
      buf,
      0x49,
      'document-format-supported',
      _encodeString('application/pdf'),
    );
    _addAdditionalValue(buf, 0x49, _encodeString('image/urf'));
    _addAdditionalValue(buf, 0x49, _encodeString('image/jpeg'));
    _addAdditionalValue(buf, 0x49, _encodeString('application/octet-stream'));

    // Default format
    _addAttribute(
      buf,
      0x49,
      'document-format-default',
      _encodeString('application/pdf'),
    );

    // Operations supported
    _addAttribute(
      buf,
      0x23,
      'operations-supported',
      _encodeInt32(0x0002),
    ); // Print-Job
    _addAdditionalValue(buf, 0x23, _encodeInt32(0x0003)); // Validate-Job
    _addAdditionalValue(buf, 0x23, _encodeInt32(0x0008)); // Cancel-Job
    _addAdditionalValue(buf, 0x23, _encodeInt32(0x0009)); // Get-Job-Attributes
    _addAdditionalValue(buf, 0x23, _encodeInt32(0x000A)); // Get-Jobs
    _addAdditionalValue(
      buf,
      0x23,
      _encodeInt32(0x000B),
    ); // Get-Printer-Attributes

    // Capabilities
    _addAttribute(buf, 0x22, 'color-supported', [0x01]); // true
    _addAttribute(buf, 0x22, 'printer-is-accepting-jobs', [0x01]); // true
    _addAttribute(buf, 0x41, 'ipp-versions-supported', _encodeString('2.0'));
    _addAdditionalValue(buf, 0x41, _encodeString('1.1'));
    _addAdditionalValue(buf, 0x41, _encodeString('1.0'));
    _addAttribute(buf, 0x49, 'uri-security-supported', _encodeString('none'));
    _addAttribute(
      buf,
      0x49,
      'uri-authentication-supported',
      _encodeString('none'),
    );
    _addAttribute(
      buf,
      0x44,
      'media-default',
      _encodeString('iso_a4_210x297mm'),
    );
    _addAttribute(
      buf,
      0x44,
      'media-supported',
      _encodeString('iso_a4_210x297mm'),
    );
    _addAdditionalValue(buf, 0x44, _encodeString('na_letter_8.5x11in'));
    _addAttribute(buf, 0x44, 'sides-supported', _encodeString('one-sided'));
    _addAttribute(buf, 0x44, 'sides-default', _encodeString('one-sided'));

    // PDL override supported
    _addAttribute(
      buf,
      0x44,
      'pdl-override-supported',
      _encodeString('attempted'),
    );

    // URF supported (Apple Raster) — REQUIRED for AirPrint
    _addAttribute(buf, 0x44, 'urf-supported', _encodeString('W8'));
    _addAdditionalValue(buf, 0x44, _encodeString('SRGB24'));
    _addAdditionalValue(buf, 0x44, _encodeString('CP1'));
    _addAdditionalValue(buf, 0x44, _encodeString('RS600'));
    _addAdditionalValue(buf, 0x44, _encodeString('IS1-2'));
    _addAdditionalValue(buf, 0x44, _encodeString('PQ3-4'));

    // Copies supported
    _addAttribute(buf, 0x33, 'copies-supported', [
      ..._encodeInt32(1),
      ..._encodeInt32(999),
    ]);
    _addAttribute(buf, 0x23, 'copies-default', _encodeInt32(1));

    // End of attributes
    buf.addByte(0x03);

    return buf.toBytes();
  }

  // ─── Print-Job handler ────────────────────────────────────────────────

  Uint8List _handlePrintJob(
    int requestId,
    Uint8List body,
    String host,
    int port,
  ) {
    // Parse past the IPP attributes to find the document data
    int pos = 8; // skip header
    String jobName = 'Untitled';
    String mimeType = 'application/pdf';

    // Parse attribute groups until end-of-attributes (0x03)
    while (pos < body.length && body[pos] != 0x03) {
      if (body[pos] >= 0x01 && body[pos] <= 0x0F) {
        // Group delimiter tag
        pos++;
        continue;
      }

      // Value tag
      final valueTag = body[pos];
      pos++;

      // Name length
      if (pos + 2 > body.length) break;
      final nameLen = (body[pos] << 8) | body[pos + 1];
      pos += 2;

      // Name
      String attrName = '';
      if (nameLen > 0 && pos + nameLen <= body.length) {
        attrName = String.fromCharCodes(body.sublist(pos, pos + nameLen));
      }
      pos += nameLen;

      // Value length
      if (pos + 2 > body.length) break;
      final valueLen = (body[pos] << 8) | body[pos + 1];
      pos += 2;

      // Value
      if (valueLen > 0 && pos + valueLen <= body.length) {
        if (attrName == 'job-name' && valueTag == 0x41) {
          jobName = utf8.decode(
            body.sublist(pos, pos + valueLen),
            allowMalformed: true,
          );
        } else if (attrName == 'document-format' && valueTag == 0x49) {
          mimeType = String.fromCharCodes(body.sublist(pos, pos + valueLen));
        }
      }
      pos += valueLen;
    }

    // Skip end-of-attributes tag (0x03)
    if (pos < body.length && body[pos] == 0x03) {
      pos++;
    }

    // Everything after is document data
    final documentData = pos < body.length
        ? Uint8List.fromList(body.sublist(pos))
        : Uint8List(0);

    final jobId = _nextJobId++;

    debugPrint('🖨️ IPP PRINT-JOB #$jobId');
    debugPrint('  Job name: $jobName');
    debugPrint('  MIME type: $mimeType');
    debugPrint('  Document: ${documentData.length} bytes');

    // Deliver the print data
    if (documentData.isNotEmpty) {
      onPrintJobReceived?.call(jobName, mimeType, documentData);
    }

    // Build response
    final buf = BytesBuilder();

    // IPP header
    buf.addByte(0x02);
    buf.addByte(0x00);
    buf.add([0x00, 0x00]); // successful-ok
    buf.add(_encodeInt32(requestId));

    // Operation attributes
    buf.addByte(0x01);
    _addAttribute(buf, 0x47, 'attributes-charset', _encodeString('utf-8'));
    _addAttribute(
      buf,
      0x48,
      'attributes-natural-language',
      _encodeString('en'),
    );

    // Job attributes
    buf.addByte(0x02);
    _addAttribute(buf, 0x21, 'job-id', _encodeInt32(jobId));
    _addAttribute(
      buf,
      0x45,
      'job-uri',
      _encodeString('ipp://$host:$port/ipp/jobs/$jobId'),
    );
    _addAttribute(buf, 0x23, 'job-state', _encodeInt32(9)); // completed
    _addAttribute(
      buf,
      0x41,
      'job-state-reasons',
      _encodeString('job-completed-successfully'),
    );

    buf.addByte(0x03); // end-of-attributes
    return buf.toBytes();
  }

  // ─── Get-Jobs response ────────────────────────────────────────────────

  Uint8List _buildGetJobsResponse(int requestId) {
    final buf = BytesBuilder();
    buf.addByte(0x02);
    buf.addByte(0x00);
    buf.add([0x00, 0x00]); // successful-ok
    buf.add(_encodeInt32(requestId));

    buf.addByte(0x01);
    _addAttribute(buf, 0x47, 'attributes-charset', _encodeString('utf-8'));
    _addAttribute(
      buf,
      0x48,
      'attributes-natural-language',
      _encodeString('en'),
    );

    // No active jobs — empty list
    buf.addByte(0x03);
    return buf.toBytes();
  }

  // ─── Get-Job-Attributes response ──────────────────────────────────────

  Uint8List _buildGetJobAttributesResponse(int requestId) {
    final buf = BytesBuilder();
    buf.addByte(0x02);
    buf.addByte(0x00);
    buf.add([0x00, 0x00]); // successful-ok
    buf.add(_encodeInt32(requestId));

    buf.addByte(0x01);
    _addAttribute(buf, 0x47, 'attributes-charset', _encodeString('utf-8'));
    _addAttribute(
      buf,
      0x48,
      'attributes-natural-language',
      _encodeString('en'),
    );

    buf.addByte(0x02); // job attributes group
    _addAttribute(buf, 0x23, 'job-state', _encodeInt32(9)); // completed
    _addAttribute(
      buf,
      0x41,
      'job-state-reasons',
      _encodeString('job-completed-successfully'),
    );

    buf.addByte(0x03);
    return buf.toBytes();
  }

  // ─── Simple response (success/error) ──────────────────────────────────

  Uint8List _buildSimpleResponse(int requestId, int statusCode) {
    final buf = BytesBuilder();
    buf.addByte(0x02);
    buf.addByte(0x00);
    buf.add([(statusCode >> 8) & 0xFF, statusCode & 0xFF]);
    buf.add(_encodeInt32(requestId));

    buf.addByte(0x01);
    _addAttribute(buf, 0x47, 'attributes-charset', _encodeString('utf-8'));
    _addAttribute(
      buf,
      0x48,
      'attributes-natural-language',
      _encodeString('en'),
    );

    buf.addByte(0x03);
    return buf.toBytes();
  }

  // ─── IPP attribute encoding helpers ───────────────────────────────────

  void _addAttribute(
    BytesBuilder buf,
    int valueTag,
    String name,
    List<int> value,
  ) {
    buf.addByte(valueTag);
    buf.add(_encodeInt16(name.length));
    buf.add(utf8.encode(name));
    buf.add(_encodeInt16(value.length));
    buf.add(value);
  }

  /// Add an additional value for the previous attribute (no name, just value).
  void _addAdditionalValue(BytesBuilder buf, int valueTag, List<int> value) {
    buf.addByte(valueTag);
    buf.add([0x00, 0x00]); // zero-length name = additional value
    buf.add(_encodeInt16(value.length));
    buf.add(value);
  }

  List<int> _encodeString(String s) => utf8.encode(s);

  List<int> _encodeInt32(int v) => [
    (v >> 24) & 0xFF,
    (v >> 16) & 0xFF,
    (v >> 8) & 0xFF,
    v & 0xFF,
  ];

  List<int> _encodeInt16(int v) => [(v >> 8) & 0xFF, v & 0xFF];
}
