import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../db/database.dart';
import '../llm/gemini_client.dart';
import '../secure/secrets.dart';

/// Long-term memory about the user's life.
///
/// * Facts are atomic rows; changed facts are superseded, never overwritten,
///   so history ("used to X, now Y") is kept.
/// * After every chat exchange, [extractFrom] asks the fast model what changed.
/// * Prompts include all facts while there are few, or profile facts plus the
///   most relevant ones (embedding similarity) once there are many.
class MemoryService {
  MemoryService(this.db, this.gemini, this.settings);

  final AppDatabase db;
  final GeminiClient gemini;
  final ModelSettings settings;

  static const categories = [
    'profile', 'preference', 'goal', 'routine', 'person', 'work', //
    'health', 'finance', 'learning', 'other',
  ];

  static const _allInPromptLimit = 60;

  SimpleSelectStatement<$MemoriesTable, Memory> _activeQuery() =>
      db.select(db.memories)
        ..where((t) => t.supersededBy.isNull())
        ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);

  Future<List<Memory>> active() => _activeQuery().get();

  Stream<List<Memory>> watchActive() => _activeQuery().watch();

  /// Memory text for a system prompt.
  Future<String> profileText({String? query}) async {
    var mems = await active();
    if (mems.length > _allInPromptLimit) {
      final profile = mems.where((m) => m.category == 'profile').take(20);
      final related = query == null
          ? mems.take(20)
          : await relevant(query, mems.where((m) => m.category != 'profile'));
      mems = [...profile, ...related];
    }
    if (mems.isEmpty) return '(nothing yet)';
    return mems.map((m) => '- [#${m.id} ${m.category}] ${m.content}').join('\n');
  }

  Future<List<Memory>> relevant(String query, Iterable<Memory> pool,
      {int k = 20}) async {
    final candidates = pool.where((m) => m.embedding != null).toList();
    if (candidates.isEmpty) return pool.take(k).toList();
    final List<double> q;
    try {
      q = await gemini.embed(query);
    } catch (_) {
      return pool.take(k).toList();
    }
    final scored = [
      for (final m in candidates) (m, _cosine(q, _unpack(m.embedding!))),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final s in scored.take(k)) s.$1];
  }

  Future<int> remember(String category, String content,
      {double confidence = 0.8}) async {
    Uint8List? embedding;
    try {
      embedding = _pack(await gemini.embed(content));
    } catch (e) {
      debugPrint('embedding failed, storing without: $e');
    }
    return db.into(db.memories).insert(MemoriesCompanion.insert(
          category: categories.contains(category) ? category : 'other',
          content: content,
          confidence: Value(confidence),
          embedding: Value(embedding),
        ));
  }

  Future<void> forget(int id) async {
    await (db.update(db.memories)..where((t) => t.id.equals(id))).write(
        MemoriesCompanion(supersededBy: const Value(0), updatedAt: Value(DateTime.now())));
  }

  Future<void> replace(int id, String newContent) async {
    final old = await (db.select(db.memories)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (old == null || old.supersededBy != null) return;
    final newId = await remember(old.category, newContent);
    await (db.update(db.memories)..where((t) => t.id.equals(id))).write(
        MemoriesCompanion(supersededBy: Value(newId), updatedAt: Value(DateTime.now())));
  }

  /// Runs after each exchange. Never throws: memory is best-effort.
  Future<void> extractFrom(String userText, String reply) async {
    try {
      final known = await profileText(query: userText);
      final result = await gemini.generate(
        model: settings.fastModel,
        purpose: 'memory',
        temperature: 0,
        system: _extractionPrompt,
        contents: [
          GeminiClient.userText(
              'Known facts:\n$known\n\nLatest exchange:\nUser: $userText\nAssistant: $reply'),
        ],
        responseSchema: _extractionSchema,
      );
      final json = jsonDecode(result.text) as Map<String, dynamic>;

      for (final a in (json['add'] as List? ?? const []).cast<Map>()) {
        final content = '${a['content'] ?? ''}'.trim();
        if (content.isEmpty) continue;
        await remember('${a['category'] ?? 'other'}', content,
            confidence: (a['confidence'] as num?)?.toDouble() ?? 0.8);
      }
      for (final u in (json['update'] as List? ?? const []).cast<Map>()) {
        final id = (u['id'] as num?)?.toInt();
        final content = '${u['content'] ?? ''}'.trim();
        if (id != null && content.isNotEmpty) await replace(id, content);
      }
      for (final id in (json['remove'] as List? ?? const [])) {
        if (id is num) await forget(id.toInt());
      }
    } catch (e) {
      debugPrint('memory extraction failed: $e');
    }
  }

  static const _extractionPrompt = '''
You maintain a long-term memory of facts about the USER (not the assistant).
Given the known facts and the latest exchange, return only what changed:
- add: new durable facts (identity, routine, goals, preferences, people, work,
  health, finances, things they are learning, stocks they hold or watch).
  One fact per item, written in third person ("User wakes at 6:30").
- update: a known fact (by id) that the user has changed or refined.
- remove: ids of facts the user said are wrong or asked to forget.
Ignore small talk, one-off requests, and anything already known.
Never store secrets such as passwords, API keys or card numbers.
If nothing changed, return empty lists.''';

  static const _extractionSchema = {
    'type': 'OBJECT',
    'properties': {
      'add': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'category': {'type': 'STRING', 'enum': categories},
            'content': {'type': 'STRING'},
            'confidence': {'type': 'NUMBER'},
          },
          'required': ['category', 'content'],
        },
      },
      'update': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'id': {'type': 'INTEGER'},
            'content': {'type': 'STRING'},
          },
          'required': ['id', 'content'],
        },
      },
      'remove': {
        'type': 'ARRAY',
        'items': {'type': 'INTEGER'},
      },
    },
    'required': ['add', 'update', 'remove'],
  };

  static Uint8List _pack(List<double> v) =>
      Float32List.fromList(v).buffer.asUint8List();

  // Copy first: blobs from SQLite may not be 4-byte aligned.
  static Float32List _unpack(Uint8List bytes) =>
      Float32List.view(Uint8List.fromList(bytes).buffer);

  static double _cosine(List<double> a, Float32List b) {
    final n = math.min(a.length, b.length);
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < n; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na == 0 || nb == 0) return 0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }
}
