import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/features/chat/di/chat_di.dart';
import 'package:bebidas_delivery_app/features/chat/domain/entities/chat_conversation.dart';
import 'package:bebidas_delivery_app/features/chat/domain/entities/chat_message.dart';
import 'package:bebidas_delivery_app/features/chat/domain/entities/conversation.dart';
import 'package:bebidas_delivery_app/features/chat/domain/repositories/chat_repository.dart';
import 'package:bebidas_delivery_app/features/chat/infrastructure/mappers/chat_mapper.dart';
import 'package:bebidas_delivery_app/features/chat/infrastructure/repositories/in_memory_chat_repository.dart';
import 'package:bebidas_delivery_app/features/chat/infrastructure/repositories/supabase_chat_repository.dart';
import 'package:bebidas_delivery_app/features/event_services/di/event_services_di.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';

void main() {
  const convUuid = '11111111-1111-4111-8111-111111111111';
  const clientUuid = '22222222-2222-4222-8222-222222222222';
  const storeUuid = '33333333-3333-4333-8333-333333333333';
  const msgUuid = '44444444-4444-4444-8444-444444444444';

  group('ChatMapper', () {
    test('convierte ConversationType <-> snake_case DB', () {
      for (final type in ConversationType.values) {
        final db = ChatMapper.conversationTypeToDb(type);
        expect(ChatMapper.conversationTypeFromDb(db), type);
      }
      expect(
        ChatMapper.conversationTypeToDb(ConversationType.orderSupport),
        'order_support',
      );
      expect(
        ChatMapper.conversationTypeToDb(ConversationType.storeInquiry),
        'store_inquiry',
      );
      expect(
        ChatMapper.conversationTypeToDb(ConversationType.serviceInquiry),
        'service_inquiry',
      );
    });

    test('messageToInsertMap omite id no-UUID y conserva UUID válido', () {
      final nonUuid = ChatMessage(
        id: 'msg-12345',
        conversationId: convUuid,
        senderId: clientUuid,
        senderName: 'Ana',
        text: 'Hola',
        sentAt: DateTime.utc(2026, 12, 10, 10),
      );
      final map1 = ChatMapper.messageToInsertMap(nonUuid);
      expect(map1.containsKey('id'), isFalse);
      expect(map1['content'], 'Hola');

      final withUuid = nonUuid.copyWith(id: msgUuid);
      final map2 = ChatMapper.messageToInsertMap(withUuid);
      expect(map2['id'], msgUuid);
    });

    test('chatConversationFromRow calcula unreadCount usando last_read_at', () {
      final row = {
        'id': convUuid,
        'type': 'store_inquiry',
        'order_id': null,
        'subject_id': storeUuid,
        'subject_title': 'Licorera El Barril',
        'created_at': '2026-12-10T09:00:00.000Z',
        'updated_at': '2026-12-10T10:15:00.000Z',
        'conversation_participants': [
          {
            'conversation_id': convUuid,
            'user_id': clientUuid,
            'role': 'client',
            'last_read_at': '2026-12-10T10:05:00.000Z',
            'joined_at': '2026-12-10T09:00:00.000Z',
          },
          {
            'conversation_id': convUuid,
            'user_id': storeUuid,
            'role': 'store',
            'last_read_at': null,
            'joined_at': '2026-12-10T09:00:00.000Z',
          },
        ],
      };

      final messages = [
        ChatMessage(
          id: 'm1',
          conversationId: convUuid,
          senderId: storeUuid,
          text: 'Leído',
          sentAt: DateTime.utc(2026, 12, 10, 10, 0),
        ),
        ChatMessage(
          id: 'm2',
          conversationId: convUuid,
          senderId: storeUuid,
          text: 'No leído',
          sentAt: DateTime.utc(2026, 12, 10, 10, 10),
        ),
        ChatMessage(
          id: 'm3',
          conversationId: convUuid,
          senderId: clientUuid,
          text: 'Mío',
          sentAt: DateTime.utc(2026, 12, 10, 10, 15),
        ),
      ];

      final conv = ChatMapper.chatConversationFromRow(
        row,
        currentUserId: clientUuid,
        messages: messages,
      );
      expect(conv.role, ChatPeerRole.store);
      expect(conv.counterpartId, storeUuid);
      expect(conv.counterpartName, 'Licorera El Barril');
      expect(conv.unreadCount, 1);
      expect(conv.lastMessage?.id, 'm3');
    });
  });

  group('SupabaseChatRepository (HTTP/RPC simulado)', () {
    late HttpServer server;
    late SupabaseClient client;
    late SupabaseChatRepository repo;
    late int statusCode;
    late Object? responseBody;
    String? lastMethod;
    String? lastPath;
    Map<String, dynamic>? lastBody;

    setUp(() async {
      statusCode = 200;
      responseBody = const [];
      lastMethod = null;
      lastPath = null;
      lastBody = null;

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        lastMethod = req.method;
        lastPath = req.uri.path;
        final rawBody = await utf8.decoder.bind(req).join();
        if (rawBody.isNotEmpty) {
          final decoded = jsonDecode(rawBody);
          if (decoded is Map<String, dynamic>) {
            lastBody = decoded;
          }
        }
        req.response.statusCode = statusCode;
        if (statusCode != 204) {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(responseBody));
        }
        await req.response.close();
      });

      client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-anon-key',
      );
      repo = SupabaseChatRepository(client);
    });

    tearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });

    test(
      'createConversation invoca RPC create_conversation_with_participants',
      () async {
        responseBody = {
          'id': convUuid,
          'type': 'store_inquiry',
          'order_id': null,
          'subject_id': storeUuid,
          'subject_title': 'Licorera Central',
          'created_at': '2026-12-10T10:00:00.000Z',
          'updated_at': '2026-12-10T10:00:00.000Z',
          'conversation_participants': [
            {
              'conversation_id': convUuid,
              'user_id': clientUuid,
              'role': 'client',
              'joined_at': '2026-12-10T10:00:00.000Z',
            },
            {
              'conversation_id': convUuid,
              'user_id': storeUuid,
              'role': 'store',
              'joined_at': '2026-12-10T10:00:00.000Z',
            },
          ],
        };

        final res = await repo.createConversation(
          type: ConversationType.storeInquiry,
          participants: [
            ConversationParticipant(
              userId: clientUuid,
              role: 'client',
              joinedAt: DateTime.utc(2026, 12, 10, 10),
            ),
            ConversationParticipant(
              userId: storeUuid,
              role: 'store',
              joinedAt: DateTime.utc(2026, 12, 10, 10),
            ),
          ],
          subjectId: storeUuid,
          subjectTitle: 'Licorera Central',
        );

        expect(res.isSuccess, isTrue);
        expect(lastPath, '/rest/v1/rpc/create_conversation_with_participants');
        expect(lastBody?['p_type'], 'store_inquiry');
        expect(lastBody?['p_subject_id'], storeUuid);
        expect(res.dataOrNull?.id, convUuid);
        expect(res.dataOrNull?.participants, hasLength(2));
      },
    );

    test('sendMessage inserta en chat_messages y mapea 42501 a UnauthorizedFailure', () async {
      statusCode = 201;
      responseBody = {};
      final msg = ChatMessage(
        id: 'msg-local-1',
        conversationId: convUuid,
        senderId: clientUuid,
        senderName: 'Cliente',
        text: 'Buenas tardes',
        sentAt: DateTime.utc(2026, 12, 10, 10),
      );

      final ok = await repo.sendMessage(msg);
      expect(ok.isSuccess, isTrue);
      expect(lastMethod, 'POST');
      expect(lastPath, '/rest/v1/chat_messages');
      expect(lastBody?.containsKey('id'), isFalse);
      expect(lastBody?['content'], 'Buenas tardes');

      statusCode = 403;
      responseBody = {
        'code': '42501',
        'message': 'new row violates row-level security policy',
      };
      final denied = await repo.sendMessage(msg);
      expect(denied.isFailure, isTrue);
      expect(denied.failureOrNull, isA<UnauthorizedFailure>());
    });

    test(
      'markAsRead actualiza last_read_at, acota fechas futuras y mapea 22007',
      () async {
        statusCode = 204;
        responseBody = {};
        final res = await repo.markAsRead(
          conversationId: convUuid,
          userId: clientUuid,
          readAt: DateTime.utc(2026, 12, 10, 11),
        );

        expect(res.isSuccess, isTrue);
        expect(lastMethod, 'PATCH');
        expect(lastPath, '/rest/v1/conversation_participants');
        expect(lastBody?['last_read_at'], '2026-12-10T11:00:00.000Z');

        final futureRes = await repo.markAsRead(
          conversationId: convUuid,
          userId: clientUuid,
          readAt: DateTime.now().toUtc().add(const Duration(days: 5)),
        );
        expect(futureRes.isSuccess, isTrue);
        final sentAt = DateTime.parse(lastBody?['last_read_at'] as String);
        expect(
          sentAt.isBefore(
            DateTime.now().toUtc().add(const Duration(seconds: 5)),
          ),
          isTrue,
        );

        statusCode = 400;
        responseBody = {
          'code': '22007',
          'message': 'last_read_at no puede retroceder ni limpiarse',
        };
        final rollback = await repo.markAsRead(
          conversationId: convUuid,
          userId: clientUuid,
          readAt: DateTime.utc(2026, 12, 10, 10),
        );
        expect(rollback.isFailure, isTrue);
        expect(rollback.failureOrNull, isA<ValidationFailure>());
      },
    );

    test('getMessagesStream y getConversationsStream cancelan suscripciones sin error', () async {
      responseBody = const [];
      final msgSub = repo.getMessagesStream(convUuid).listen((_) {});
      final convSub = repo.getConversationsStream(clientUuid).listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await msgSub.cancel();
      await convSub.cancel();
      await repo.dispose();
    });
  });

  group('ChatDi fallback', () {
    test(
      'registra InMemoryChatRepository cuando Supabase no está configurado',
      () {
        sl.reset();
        UsersDi().registerDependencies(sl);
        StoresProductsDi().registerDependencies(sl);
        EventServicesDi().registerDependencies(sl);
        ChatDi().registerDependencies(sl);
        expect(sl.get<ChatRepository>(), isA<InMemoryChatRepository>());
      },
    );
  });
}
