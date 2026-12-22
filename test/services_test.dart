import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/google/gmail_service.dart';
import 'package:ulearn_app/core/google/google_client.dart';
import 'package:ulearn_app/core/google/google_services.dart';
import 'package:ulearn_app/core/intake/share_intake.dart';
import 'package:ulearn_app/core/interview/interview_service.dart';
import 'package:ulearn_app/core/llm/gemini_client.dart';
import 'package:ulearn_app/core/scheduler/watchers.dart';
import 'package:ulearn_app/core/voice/live_protocol.dart';
import 'package:ulearn_app/core/voice/speech.dart';

/// Answers requests from [handler] and records them.
class _Server implements HttpClientAdapter {
  _Server(this.handler);

  final (int, Object) Function(RequestOptions r, String body) handler;
  final requests = <(RequestOptions, String)>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    final text = body == null ? '' : utf8.decode([for (final b in await body.toList()) ...b]);
    requests.add((o, text));
    final (status, json) = handler(o, text);
    return ResponseBody.fromString(jsonEncode(json), status, headers: {
      'content-type': ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

GoogleClient _client(_Server server, {List<String>? dropped}) => GoogleClient(
      dio: Dio()..httpClientAdapter = server,
      token: () async => 'token${dropped?.length ?? 0}',
      dropToken: (t) async => dropped?.add(t),
    );

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('google client', () {
    test('a stale token is dropped and the request retried once', () async {
      final dropped = <String>[];
      final server = _Server((r, _) => r.headers['Authorization'] == 'Bearer token0'
          ? (401, {'error': {'message': 'expired'}})
          : (200, {'ok': true}));
      expect(await _client(server, dropped: dropped).get('https://x.test/'), {'ok': true});
      expect(dropped, ['token0']);
    });

    test('other errors carry Google\'s message', () async {
      final server = _Server((_, _) => (403, {'error': {'message': 'API not enabled'}}));
      await expectLater(_client(server).get('https://x.test/'),
          throwsA(isA<GoogleApiException>().having((e) => '$e', 'text', contains('API not enabled'))));
      expect(server.requests, hasLength(1));
    });
  });

  group('gmail', () {
    test('line breaks can\'t add headers', () {
      final mime = utf8.decode(base64Url.decode(GmailService.encodeMime(
          to: 'a@example.com\r\nBcc: spy@example.com', subject: 'Hi\nX: y ✓', body: 'Line 1\nनमस्ते')));
      final [head, body] = mime.split('\r\n\r\n');
      final lines = head.split('\r\n');
      expect(lines.first, 'To: a@example.com Bcc: spy@example.com');
      expect(lines.where((l) => l.startsWith('Bcc') || l.startsWith('X:')), isEmpty);
      expect(lines[1], 'Subject: =?UTF-8?B?${base64.encode(utf8.encode('Hi X: y ✓'))}?=');
      expect(utf8.decode(base64.decode(body)), 'Line 1\nनमस्ते');
    });

    test('nested plain text wins over HTML', () {
      final payload = {
        'mimeType': 'multipart/mixed',
        'parts': [
          {
            'mimeType': 'multipart/alternative',
            'parts': [
              {'mimeType': 'text/html', 'body': {'data': _b64('<p>html</p>')}},
              {'mimeType': 'text/plain', 'body': {'data': _b64('plain ✓')}},
            ],
          },
        ],
      };
      expect(GmailService.plainBody(payload), 'plain ✓');
      expect(
          GmailService.plainBody({'mimeType': 'text/html', 'body': {'data': _b64('<p>only <b>html</b></p>')}}),
          'only html');
    });

    test('a reply joins the thread', () async {
      final server = _Server((r, _) => r.method == 'GET'
          ? (200, {
              'threadId': 'T1',
              'payload': {
                'headers': [
                  {'name': 'Message-Id', 'value': '<m1@x>'}
                ]
              },
            })
          : (200, {'id': 'D1'}));
      await GmailService(_client(server)).draft(to: 'a@example.com', subject: 'Re', body: 'b', replyTo: 'M1');
      expect(server.requests.last.$1.path, endsWith('/drafts'));
      final message = (jsonDecode(server.requests.last.$2) as Map)['message'] as Map;
      expect(message['threadId'], 'T1');
      expect(utf8.decode(base64Url.decode(message['raw'] as String)), contains('In-Reply-To: <m1@x>'));
    });
  });

  test('html to text', () {
    expect(
        htmlToText('<head><title>x</title></head><h1>Phone &amp; case</h1><script>bad()</script>'
            '<div>Price:&nbsp;<b>&#8377;999</b></div><!-- hidden --><p>In   stock</p>'),
        'Phone & case\nPrice: ₹999\nIn stock');
  });

  group('prices', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('creates a sheet, writes formulas and skips unknown symbols', () async {
      final server = _Server((r, _) => switch (r.method) {
            'POST' => (200, {'spreadsheetId': 'S1'}),
            'PUT' => (200, {}),
            _ => (200, {
                'values': [
                  ['NSE:TCS', 4100.5],
                  ['NSE:NOPE', ''],
                ]
              }),
          });
      expect(await GoogleServices(_client(server)).prices(['NSE:TCS', 'NSE:NOPE']), {'NSE:TCS': 4100.5});
      final put = server.requests.firstWhere((r) => r.$1.method == 'PUT');
      expect(put.$1.path, contains('/S1/values/A1:B2'));
      expect(put.$2, contains('GOOGLEFINANCE'));
    });

    test('formula injection is refused before any request', () async {
      final server = _Server((_, _) => (200, {}));
      await expectLater(GoogleServices(_client(server)).prices(['A","price")&IMPORTXML("http://x']),
          throwsArgumentError);
      expect(server.requests, isEmpty);
    });

    test('limits', () {
      final [a] = PriceAlert.parse('{"alerts":[{"symbol":"nse:tcs","above":100,"below":50.5}]}');
      expect(a.symbol, 'NSE:TCS');
      expect([a.sideOf(100), a.sideOf(75), a.sideOf(50.5)], ['above', 'inside', 'below']);
    });
  });

  test('page changes', () {
    final d = Watchers.changedLines('a\nprice 10\nc', 'a\nprice 8\nc');
    expect((d.removed, d.added), ('price 10', 'price 8'));
    expect(Watchers.changedLines('a\nb', 'b\na').added, '(none)');
  });

  group('live protocol', () {
    test('one message can hold audio, transcript and flags, in a binary frame', () {
      final e = LiveEvent.parse(Uint8List.fromList(utf8.encode(jsonEncode({
        'serverContent': {
          'modelTurn': {
            'parts': [
              {'inlineData': {'mimeType': 'audio/pcm;rate=24000', 'data': base64.encode([1, 2, 3, 4])}},
              {'text': 'thought'},
            ]
          },
          'outputTranscription': {'text': 'Hello'},
          'turnComplete': true,
        },
        'usageMetadata': {'promptTokenCount': 5, 'responseTokenCount': 7},
      }))));
      expect(e.audio.single, [1, 2, 3, 4]);
      expect((e.said, e.turnComplete, e.promptTokens, e.outputTokens), ('Hello', true, 5, 7));
    });

    test('setup complete, resumption and go-away', () {
      expect(LiveEvent.parse('{"setupComplete":{}}').ready, isTrue);
      expect(LiveEvent.parse('{"goAway":{"timeLeft":"10s"}}').goAway, isTrue);
      expect(LiveEvent.parse('{"sessionResumptionUpdate":{"resumable":true,"newHandle":"h"}}').resumeHandle, 'h');
      expect(LiveEvent.parse('{"sessionResumptionUpdate":{"resumable":false}}').resumeHandle, isNull);
    });

    test('setup message', () {
      final s = (jsonDecode(LiveEvent.setup(model: 'm', system: 's')) as Map)['setup'] as Map;
      expect(s['model'], 'models/m');
      expect(s['sessionResumption'], isEmpty);
    });

    test('picks a conversation model', () {
      expect(GeminiClient.pickLiveModel(['gemini-4-live', 'gemini-live-1']), 'gemini-live-1');
      expect(GeminiClient.pickLiveModel(['gemini-4-live-translate', 'gemini-live-duplex-1']), isNull);
      expect(GeminiClient.pickLiveModel(['gemini-4-live-translate', 'gemini-9-live']), 'gemini-9-live');
    });
  });

  test('filler words', () {
    expect(InterviewService.countFillers('Um, I actually likely, um, you  know, did it'),
        {'um': 2, 'you know': 1, 'actually': 1});
  });

  test('speech and share text clean-up', () {
    expect(Speech.forSpeech('**Hi** [docs](https://a.b/c) https://x.y'), 'Hi docs');
    expect(ShareIntake.firstLink('Look (https://a.b/c?d=1).')?.toString(), 'https://a.b/c?d=1');
    expect(ShareIntake.firstLink('no link'), isNull);
  });
}
