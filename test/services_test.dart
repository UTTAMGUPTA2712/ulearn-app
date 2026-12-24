import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/email/email_app.dart';
import 'package:ulearn_app/core/google/google_auth.dart';
import 'package:ulearn_app/core/google/google_client.dart';
import 'package:ulearn_app/core/html_text.dart';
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

  group('email', () {
    test('text survives, and an address can\'t add hidden fields', () {
      final uri = EmailApp.mailto(
          to: 'a@example.com?bcc=spy@example.com, b@example.com', subject: 'Hi & bye +1', body: 'Line 1\nनमस्ते');
      expect(uri.queryParametersAll.keys, ['subject', 'body']);
      expect(uri.queryParameters['subject'], 'Hi & bye +1');
      expect(uri.queryParameters['body'], 'Line 1\r\nनमस्ते');
      expect(Uri.decodeComponent(uri.path), 'a@example.com?bcc=spy@example.com,b@example.com');
      expect('$uri', isNot(contains('+')), reason: 'email apps show + as a plus, not a space');
    });

    test('reports whether an email app opened', () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('ulearn/email');
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return calls.length == 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(await EmailApp.compose(subject: 's', body: 'b'), isTrue);
      expect(await EmailApp.compose(subject: 's', body: 'b'), isFalse);
      expect((calls.first.method, calls.first.arguments), ('compose', 'mailto:?subject=s&body=b'));
    });

    test('no Gmail access is requested', () {
      expect(GoogleAuth.scopes.where((s) => s.contains('gmail') || s.contains('mail.google')), isEmpty);
    });
  });

  test('html to text', () {
    expect(
        htmlToText('<head><title>x</title></head><h1>Phone &amp; case</h1><script>bad()</script>'
            '<div>Price:&nbsp;<b>&#8377;999</b></div><!-- hidden --><p>In   stock</p>'),
        'Phone & case\nPrice: ₹999\nIn stock');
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
