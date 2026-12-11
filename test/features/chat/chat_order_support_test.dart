import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/features/auth/infrastructure/mock_auth_repository.dart';
import 'package:bebidas_delivery_app/features/chat/application/dtos/chat_dtos.dart';
import 'package:bebidas_delivery_app/features/chat/application/use_cases/create_conversation_use_case.dart';
import 'package:bebidas_delivery_app/features/chat/application/use_cases/send_message_use_case.dart';
import 'package:bebidas_delivery_app/features/chat/application/use_cases/watch_messages_use_case.dart';
import 'package:bebidas_delivery_app/features/chat/domain/entities/conversation.dart';
import 'package:bebidas_delivery_app/features/chat/infrastructure/repositories/in_memory_chat_repository.dart';
import 'package:bebidas_delivery_app/features/users/application/use_cases/get_profile_use_case.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';
import 'package:bebidas_delivery_app/features/users/infrastructure/in_memory_user_repository.dart';

void main() {
  late InMemoryChatRepository chat;
  late CreateConversationUseCase createConversation;
  late SendMessageUseCase sendMessage;
  late WatchMessagesUseCase watchMessages;
  late IdentityContract client;
  late IdentityContract store;
  late IdentityContract driver;

  IdentityContract identity(String role) => IdentityContract.fromUser(
    MockAccounts.all.firstWhere((a) => a.user.role.name == role).user,
  );

  setUp(() {
    final users = InMemoryUserRepository(MockAccounts.all.map((a) => a.user));
    final getProfile = GetProfileUseCase(users);
    chat = InMemoryChatRepository();
    createConversation = CreateConversationUseCase(chat, getProfile);
    sendMessage = SendMessageUseCase(chat);
    watchMessages = WatchMessagesUseCase(chat);
    client = identity('client');
    store = identity('store');
    driver = identity('driver');
  });

  // ─── Cliente ↔ Comercio ────────────────────────────────────────────────────

  group('Cliente ↔ Comercio (storeInquiry)', () {
    Future<Conversation> openClientStore() async => (await createConversation(
      CreateConversationRequest(
        type: ConversationType.storeInquiry,
        subjectId: 'store-001',
        subjectTitle: 'Licorera El Barril',
        participants: [
          ConversationParticipant(
            userId: client.id,
            role: 'ignored',
            joinedAt: DateTime.utc(2026),
          ),
          ConversationParticipant(
            userId: store.id,
            role: 'ignored',
            joinedAt: DateTime.utc(2026),
          ),
        ],
      ),
      requester: client,
    )).dataOrNull!;

    test('crear conversación storeInquiry', () async {
      final conv = await openClientStore();
      expect(conv.type, ConversationType.storeInquiry);
      expect(conv.subjectId, 'store-001');
      expect(
        conv.participants.map((p) => p.userId),
        containsAll([client.id, store.id]),
      );
    });

    test(
      'idempotente: misma pareja + subjectId devuelve misma conversación',
      () async {
        final first = await openClientStore();
        final second = await openClientStore();
        expect(second.id, first.id);
      },
    );

    test('cliente y comercio intercambian mensajes en orden', () async {
      final conv = await openClientStore();
      final stream = (await watchMessages(
        conv.id,
        requester: store,
      )).dataOrNull!;
      final snapshots = <List<String>>[];
      final sub = stream.listen(
        (msgs) => snapshots.add(msgs.map((m) => m.text).toList()),
      );

      await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: client.id,
          text: '¿Tienen cerveza artesanal?',
        ),
        requester: client,
      );
      await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: store.id,
          text: 'Sí, tenemos varias opciones',
        ),
        requester: store,
      );
      await pumpEventQueue();
      await sub.cancel();

      expect(snapshots.last, [
        '¿Tienen cerveza artesanal?',
        'Sí, tenemos varias opciones',
      ]);
    });

    test('solo participantes pueden leer y escribir', () async {
      final conv = await openClientStore();

      final readByDriver = await watchMessages(conv.id, requester: driver);
      final writeByDriver = await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: driver.id,
          text: 'intruso',
        ),
        requester: driver,
      );

      expect(readByDriver.isFailure, isTrue);
      expect(writeByDriver.isFailure, isTrue);
    });
  });

  // ─── Cliente ↔ Repartidor (orderSupport) ──────────────────────────────────

  group('Cliente ↔ Repartidor (orderSupport)', () {
    const orderId = 'order-abc-001';

    Future<Conversation> openOrderSupport() async => (await createConversation(
      CreateConversationRequest(
        type: ConversationType.orderSupport,
        orderId: orderId,
        participants: [
          ConversationParticipant(
            userId: client.id,
            role: 'ignored',
            joinedAt: DateTime.utc(2026),
          ),
          ConversationParticipant(
            userId: driver.id,
            role: 'ignored',
            joinedAt: DateTime.utc(2026),
          ),
        ],
      ),
      requester: client,
    )).dataOrNull!;

    test('crear conversación orderSupport con orderId', () async {
      final conv = await openOrderSupport();
      expect(conv.type, ConversationType.orderSupport);
      expect(conv.orderId, orderId);
      expect(
        conv.participants.map((p) => p.userId),
        containsAll([client.id, driver.id]),
      );
    });

    test('orderSupport sin orderId es rechazado', () async {
      final result = await createConversation(
        CreateConversationRequest(
          type: ConversationType.orderSupport,
          // orderId omitted → violates ConversationPolicy
          participants: [
            ConversationParticipant(
              userId: client.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
            ConversationParticipant(
              userId: driver.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
          ],
        ),
        requester: client,
      );
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull, isA<UnauthorizedFailure>());
    });

    test('cliente y repartidor intercambian mensajes', () async {
      final conv = await openOrderSupport();
      await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: client.id,
          text: '¿Dónde estás?',
        ),
        requester: client,
      );
      await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: driver.id,
          text: 'A 5 minutos',
        ),
        requester: driver,
      );

      final msgs = (await chat.getMessages(conv.id)).dataOrNull!;
      expect(msgs.map((m) => m.text), ['¿Dónde estás?', 'A 5 minutos']);
    });

    test('comercio no puede unirse a orderSupport de pedido ajeno', () async {
      final conv = await openOrderSupport();

      final writeByStore = await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: store.id,
          text: 'intruso comercio',
        ),
        requester: store,
      );
      expect(writeByStore.isFailure, isTrue);
    });
  });

  // ─── Comercio ↔ Repartidor (orderSupport) ─────────────────────────────────

  group('Comercio ↔ Repartidor (orderSupport)', () {
    const orderId = 'order-xyz-002';

    test(
      'comercio y repartidor pueden chatear sobre el mismo pedido',
      () async {
        final conv = (await createConversation(
          CreateConversationRequest(
            type: ConversationType.orderSupport,
            orderId: orderId,
            participants: [
              ConversationParticipant(
                userId: store.id,
                role: 'ignored',
                joinedAt: DateTime.utc(2026),
              ),
              ConversationParticipant(
                userId: driver.id,
                role: 'ignored',
                joinedAt: DateTime.utc(2026),
              ),
            ],
          ),
          requester: store,
        )).dataOrNull!;

        expect(conv.type, ConversationType.orderSupport);
        expect(conv.orderId, orderId);

        await sendMessage(
          SendMessageRequest(
            conversationId: conv.id,
            senderId: store.id,
            text: 'El pedido está listo para recoger',
          ),
          requester: store,
        );
        final msgs = (await chat.getMessages(conv.id)).dataOrNull!;
        expect(msgs.single.text, 'El pedido está listo para recoger');
      },
    );
  });

  // ─── Seguridad ─────────────────────────────────────────────────────────────

  group('Seguridad', () {
    test('no se puede enviar en nombre de otro usuario', () async {
      final conv = (await createConversation(
        CreateConversationRequest(
          type: ConversationType.direct,
          participants: [
            ConversationParticipant(
              userId: client.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
            ConversationParticipant(
              userId: store.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
          ],
        ),
        requester: client,
      )).dataOrNull!;

      final spoofed = await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: driver.id, // different from requester
          text: 'suplantación',
        ),
        requester: client, // requester.id != senderId
      );
      expect(spoofed.isFailure, isTrue);
    });

    test('conversación de pedido ajeno no es accesible', () async {
      // Create order-support conv between client and driver
      final conv = (await createConversation(
        CreateConversationRequest(
          type: ConversationType.orderSupport,
          orderId: 'order-secure-003',
          participants: [
            ConversationParticipant(
              userId: client.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
            ConversationParticipant(
              userId: driver.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
          ],
        ),
        requester: client,
      )).dataOrNull!;

      // Store tries to watch — it's not a participant
      final read = await watchMessages(conv.id, requester: store);
      expect(read.isFailure, isTrue);
    });

    test('UUID real generado para mensajes', () async {
      final conv = (await createConversation(
        CreateConversationRequest(
          type: ConversationType.direct,
          participants: [
            ConversationParticipant(
              userId: client.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
            ConversationParticipant(
              userId: store.id,
              role: 'ignored',
              joinedAt: DateTime.utc(2026),
            ),
          ],
        ),
        requester: client,
      )).dataOrNull!;

      final result = await sendMessage(
        SendMessageRequest(
          conversationId: conv.id,
          senderId: client.id,
          text: 'prueba UUID',
        ),
        requester: client,
      );

      expect(result.isSuccess, isTrue);
      final msg = result.dataOrNull!;
      // Must be a valid RFC 4122 UUID v4
      final uuidPattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        caseSensitive: false,
      );
      expect(
        uuidPattern.hasMatch(msg.id),
        isTrue,
        reason: 'ID del mensaje debe ser UUID v4, fue: ${msg.id}',
      );
    });
  });
}
