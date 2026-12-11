import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/chat_conversation.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/chat_notification.dart';
import '../../domain/entities/conversation.dart';
import '../../domain/repositories/chat_repository.dart';
import '../../domain/services/chat_notification_service.dart';
import '../mappers/chat_mapper.dart';

/// Implementación de [ChatRepository] respaldada por Supabase + Realtime.
///
/// Utiliza:
/// - RPC `create_conversation_with_participants` (00010) para crear/reutilizar
///   conversaciones e insertar todos los participantes en una sola transacción.
/// - `conversation_participants.last_read_at` para tracking de lectura por usuario
///   (debido a que `chat_messages` es inmutable por RLS).
/// - Canales `RealtimeChannel` sobre `chat_messages` y `conversations` para
///   actualizar streams en vivo.
class SupabaseChatRepository implements ChatRepository {
  final SupabaseClient _client;
  final ChatNotificationService _notificationService;

  final StreamController<void> _changes = StreamController<void>.broadcast();
  final StreamController<ChatNotification> _notifications =
      StreamController<ChatNotification>.broadcast();

  SupabaseChatRepository(
    this._client, {
    ChatNotificationService? notificationService,
  }) : _notificationService =
           notificationService ?? const ChatNotificationService();

  static const _tableConversations = 'conversations';
  static const _tableParticipants = 'conversation_participants';
  static const _tableMessages = 'chat_messages';
  static const _rpcCreateConversation = 'create_conversation_with_participants';
  static const _selectConversation = '*, conversation_participants(*)';

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Stream<ChatNotification> get notificationsStream => _notifications.stream;

  @override
  Future<Result<Conversation, Failure>> createConversation({
    required ConversationType type,
    required List<ConversationParticipant> participants,
    String? orderId,
    String? subjectId,
    String? subjectTitle,
  }) async {
    try {
      final raw = await _client.rpc(
        _rpcCreateConversation,
        params: {
          'p_type': ChatMapper.conversationTypeToDb(type),
          'p_participants': ChatMapper.participantsToRpcJson(participants),
          'p_order_id': (orderId != null && ChatMapper.isValidUuid(orderId))
              ? orderId
              : null,
          'p_subject_id': subjectId,
          'p_subject_title': subjectTitle,
        },
      );
      final map = Map<String, dynamic>.from(raw as Map);
      final conversation = ChatMapper.conversationFromRow(map);
      _changes.add(null);
      return Success(conversation);
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure('Error al crear conversación: $e'));
    }
  }

  @override
  Future<Result<Conversation, Failure>> getConversation(
    String conversationId,
  ) async {
    try {
      final data = await _client
          .from(_tableConversations)
          .select(_selectConversation)
          .eq('id', conversationId)
          .maybeSingle();
      if (data == null) {
        return const FailureResult(
          NotFoundFailure('Conversación no encontrada'),
        );
      }
      return Success(ChatMapper.conversationFromRow(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure('Error al obtener conversación: $e'));
    }
  }

  @override
  Future<Result<List<Conversation>, Failure>> getConversationsForUser(
    String userId,
  ) async {
    try {
      final rows = await _client
          .from(_tableConversations)
          .select(_selectConversation)
          .order('updated_at', ascending: false);

      final list = rows
          .map(ChatMapper.conversationFromRow)
          .where((c) => c.hasParticipant(userId))
          .toList();
      return Success(list);
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure('Error al listar conversaciones: $e'));
    }
  }

  @override
  Future<Result<void, Failure>> sendMessage(ChatMessage message) async {
    try {
      await _client
          .from(_tableMessages)
          .insert(ChatMapper.messageToInsertMap(message));
      _changes.add(null);
      return const Success(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure('Error al enviar mensaje: $e'));
    }
  }

  @override
  Future<Result<List<ChatMessage>, Failure>> getMessages(
    String conversationId,
  ) async {
    try {
      final rows = await _client
          .from(_tableMessages)
          .select()
          .eq('conversation_id', conversationId)
          .order('created_at', ascending: true);

      final uid = _client.auth.currentUser?.id;
      DateTime? lastRead;
      if (uid != null) {
        final readResult = await lastReadAt(
          conversationId: conversationId,
          userId: uid,
        );
        lastRead = readResult.dataOrNull;
      }

      final messages = rows
          .map(
            (r) => ChatMapper.messageFromRow(
              r,
              currentUserId: uid,
              currentUserLastReadAt: lastRead,
            ),
          )
          .toList();
      return Success(messages);
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure('Error al cargar mensajes: $e'));
    }
  }

  @override
  Stream<List<ChatMessage>> getMessagesStream(String conversationId) {
    late final StreamController<List<ChatMessage>> controller;
    RealtimeChannel? channel;
    StreamSubscription<void>? changesSub;

    Future<void> reload() async {
      if (controller.isClosed) return;
      final res = await getMessages(conversationId);
      if (!controller.isClosed && res.isSuccess) {
        controller.add(res.dataOrNull ?? const []);
      }
    }

    controller = StreamController<List<ChatMessage>>.broadcast(
      onListen: () {
        reload();
        changesSub = _changes.stream.listen((_) => reload());
        channel = _client
            .channel('chat-messages-$conversationId')
            .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: _tableMessages,
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'conversation_id',
                value: conversationId,
              ),
              callback: (_) => reload(),
            )
            .subscribe();
      },
      onCancel: () async {
        await changesSub?.cancel();
        if (channel != null) {
          await _client.removeChannel(channel!);
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Stream<List<ChatConversation>> getConversationsStream(String userId) {
    late final StreamController<List<ChatConversation>> controller;
    RealtimeChannel? channel;
    StreamSubscription<void>? changesSub;

    Future<void> reload() async {
      if (controller.isClosed) return;
      try {
        // Single relational query: conversations + participants + last message.
        // PostgREST allows embedding with order+limit to get only the last row.
        final convRows = await _client
            .from(_tableConversations)
            .select(
              '*, '
              'conversation_participants(*), '
              'last_message:chat_messages(id,conversation_id,sender_id,'
              'sender_name,content,is_read,created_at)'
              '!inner',
            )
            .order('updated_at', ascending: false);

        // Build results from the embedded data — no per-conversation queries.
        final results = convRows.map((row) {
          final rawMessages =
              (row['last_message'] as List<dynamic>?) ?? const [];
          // Sort ascending; take last as the preview message.
          final messages =
              (rawMessages.whereType<Map<String, dynamic>>())
                  .map(ChatMapper.messageFromRow)
                  .toList()
                ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
          // Strip embedded key before passing to mapper (mapper reads
          // conversation_participants, not last_message).
          final cleanRow = Map<String, dynamic>.from(row)
            ..remove('last_message');
          return ChatMapper.chatConversationFromRow(
            cleanRow,
            currentUserId: userId,
            messages: messages,
          );
        }).toList();

        if (!controller.isClosed) {
          controller.add(results);
        }
      } catch (_) {
        // If the relational embed fails (e.g. no messages yet), fall back to
        // conversations without last-message preview.
        try {
          final convRows = await _client
              .from(_tableConversations)
              .select(_selectConversation)
              .order('updated_at', ascending: false);
          final results = convRows
              .map(
                (row) => ChatMapper.chatConversationFromRow(
                  row,
                  currentUserId: userId,
                ),
              )
              .toList();
          if (!controller.isClosed) controller.add(results);
        } catch (_) {
          // Mantiene el último snapshot válido si falla un refresco transitorio.
        }
      }
    }

    controller = StreamController<List<ChatConversation>>.broadcast(
      onListen: () {
        reload();
        changesSub = _changes.stream.listen((_) => reload());
        channel = _client
            .channel('chat-inbox-$userId')
            .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: _tableMessages,
              callback: (payload) {
                reload();
                _emitIncomingNotificationIfNeeded(payload.newRecord, userId);
              },
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: _tableConversations,
              callback: (_) => reload(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: _tableParticipants,
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'user_id',
                value: userId,
              ),
              callback: (_) => reload(),
            )
            .subscribe();
      },
      onCancel: () async {
        await changesSub?.cancel();
        if (channel != null) {
          await _client.removeChannel(channel!);
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  void _emitIncomingNotificationIfNeeded(
    Map<String, dynamic> newRecord,
    String currentUserId,
  ) {
    if (newRecord.isEmpty) return;
    final senderId = newRecord['sender_id'] as String?;
    final convId = newRecord['conversation_id'] as String?;
    if (senderId == null || convId == null || senderId == currentUserId) {
      return;
    }

    final message = ChatMapper.messageFromRow(newRecord);
    final placeholder = ChatConversation(
      id: convId,
      customerId: currentUserId,
      counterpartId: senderId,
      counterpartName: message.senderName.isNotEmpty
          ? message.senderName
          : 'Nuevo mensaje',
      role: ChatPeerRole.support,
      updatedAt: message.sentAt,
    );
    final notification = _notificationService.buildForIncomingMessage(
      conversation: placeholder,
      message: message,
      currentUserId: currentUserId,
    );
    if (notification != null && !_notifications.isClosed) {
      _notifications.add(notification);
    }
  }

  @override
  Future<Result<ChatConversation, Failure>> ensureConversation(
    ChatConversation conversation,
  ) async {
    final now = DateTime.now().toUtc();
    final inferredType = ChatMapper.inferConversationType(conversation.role);
    final created = await createConversation(
      type: inferredType,
      participants: [
        ConversationParticipant(
          userId: conversation.customerId,
          role: 'client',
          joinedAt: now,
        ),
        ConversationParticipant(
          userId: conversation.counterpartId,
          role: ChatMapper.peerRoleToDb(conversation.role),
          joinedAt: now,
        ),
      ],
      orderId: inferredType == ConversationType.orderSupport
          ? conversation.contextId
          : null,
      subjectId:
          (inferredType == ConversationType.storeInquiry ||
              inferredType == ConversationType.serviceInquiry)
          ? conversation.contextId
          : null,
      subjectTitle: conversation.contextLabel.isNotEmpty
          ? conversation.contextLabel
          : conversation.counterpartName,
    );

    return created.fold(
      onSuccess: (conv) => Success(
        ChatConversation(
          id: conv.id,
          customerId: conversation.customerId,
          counterpartId: conversation.counterpartId,
          counterpartName: conversation.counterpartName,
          role: conversation.role,
          contextId: conv.subjectId ?? conversation.contextId,
          contextLabel: conv.subjectTitle ?? conversation.contextLabel,
          lastMessage: conversation.lastMessage,
          unreadCount: conversation.unreadCount,
          updatedAt: conv.updatedAt,
        ),
      ),
      onFailure: FailureResult.new,
    );
  }

  @override
  Future<Result<void, Failure>> markAsRead({
    required String conversationId,
    required String userId,
    required DateTime readAt,
  }) async {
    try {
      final nowUtc = DateTime.now().toUtc();
      final readAtUtc = readAt.toUtc();
      final effectiveReadAt = readAtUtc.isAfter(nowUtc) ? nowUtc : readAtUtc;
      await _client
          .from(_tableParticipants)
          .update({'last_read_at': effectiveReadAt.toIso8601String()})
          .eq('conversation_id', conversationId)
          .eq('user_id', userId);
      _changes.add(null);
      return const Success(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(
        ServerFailure('Error al marcar conversación como leída: $e'),
      );
    }
  }

  @override
  Future<Result<void, Failure>> markConversationAsRead({
    required String conversationId,
    required String userId,
  }) => markAsRead(
    conversationId: conversationId,
    userId: userId,
    readAt: DateTime.now().toUtc(),
  );

  @override
  Future<Result<DateTime?, Failure>> lastReadAt({
    required String conversationId,
    required String userId,
  }) async {
    try {
      final row = await _client
          .from(_tableParticipants)
          .select('last_read_at')
          .eq('conversation_id', conversationId)
          .eq('user_id', userId)
          .maybeSingle();
      final raw = row?['last_read_at'] as String?;
      return Success(raw == null ? null : DateTime.parse(raw));
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(
        ServerFailure('Error al consultar última lectura: $e'),
      );
    }
  }

  Failure _mapPostgrestError(PostgrestException e) {
    return switch (e.code) {
      '42501' => UnauthorizedFailure(
        'No tienes permiso para realizar esta acción en el chat.',
      ),
      '23503' => const NotFoundFailure(
        'La conversación o el participante indicado no existe.',
      ),
      '23514' || '22023' || '22007' => ValidationFailure(e.message),
      _ => ServerFailure('Error de chat en servidor: ${e.message}'),
    };
  }

  Future<void> dispose() async {
    if (!_changes.isClosed) await _changes.close();
    if (!_notifications.isClosed) await _notifications.close();
  }
}
