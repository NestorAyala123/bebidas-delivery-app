import '../../domain/entities/chat_conversation.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/conversation.dart';

/// Mapper puro entre filas de Supabase y entidades del módulo Chat.
class ChatMapper {
  ChatMapper._();

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool isValidUuid(String value) => _uuidPattern.hasMatch(value.trim());

  static String conversationTypeToDb(ConversationType type) => switch (type) {
    ConversationType.direct => 'direct',
    ConversationType.orderSupport => 'order_support',
    ConversationType.storeInquiry => 'store_inquiry',
    ConversationType.serviceInquiry => 'service_inquiry',
  };

  static ConversationType conversationTypeFromDb(String raw) => switch (raw) {
    'direct' => ConversationType.direct,
    'order_support' => ConversationType.orderSupport,
    'store_inquiry' => ConversationType.storeInquiry,
    'service_inquiry' => ConversationType.serviceInquiry,
    _ => ConversationType.direct,
  };

  static String peerRoleToDb(ChatPeerRole role) => switch (role) {
    ChatPeerRole.store => 'store',
    ChatPeerRole.eventProvider => 'event_provider',
    ChatPeerRole.driver => 'driver',
    ChatPeerRole.support => 'support',
  };

  static ChatPeerRole peerRoleFromDb(
    String? participantRole,
    ConversationType type,
  ) {
    switch (participantRole) {
      case 'store':
        return ChatPeerRole.store;
      case 'event_provider':
      case 'eventProvider':
        return ChatPeerRole.eventProvider;
      case 'driver':
        return ChatPeerRole.driver;
      case 'support':
        return ChatPeerRole.support;
    }
    return switch (type) {
      ConversationType.storeInquiry => ChatPeerRole.store,
      ConversationType.serviceInquiry => ChatPeerRole.eventProvider,
      ConversationType.orderSupport => ChatPeerRole.driver,
      ConversationType.direct => ChatPeerRole.support,
    };
  }

  static ConversationType inferConversationType(ChatPeerRole role) =>
      switch (role) {
        ChatPeerRole.store => ConversationType.storeInquiry,
        ChatPeerRole.eventProvider => ConversationType.serviceInquiry,
        ChatPeerRole.driver => ConversationType.orderSupport,
        ChatPeerRole.support => ConversationType.direct,
      };

  static ConversationParticipant participantFromRow(Map<String, dynamic> row) {
    return ConversationParticipant(
      userId: row['user_id'] as String,
      role: (row['role'] as String?) ?? 'member',
      joinedAt: DateTime.parse(row['joined_at'] as String),
    );
  }

  static List<Map<String, dynamic>> participantsToRpcJson(
    List<ConversationParticipant> participants,
  ) {
    return [
      for (final p in participants) {'user_id': p.userId, 'role': p.role},
    ];
  }

  static Conversation conversationFromRow(Map<String, dynamic> row) {
    final rawParticipants =
        (row['conversation_participants'] as List<dynamic>?) ?? const [];
    final participants = rawParticipants
        .whereType<Map<String, dynamic>>()
        .map(participantFromRow)
        .toList();

    return Conversation(
      id: row['id'] as String,
      type: conversationTypeFromDb(row['type'] as String),
      participants: List.unmodifiable(participants),
      orderId: row['order_id'] as String?,
      subjectId: row['subject_id'] as String?,
      subjectTitle: row['subject_title'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  static ChatMessage messageFromRow(
    Map<String, dynamic> row, {
    String? currentUserId,
    DateTime? currentUserLastReadAt,
  }) {
    final sentAt = DateTime.parse(row['created_at'] as String);
    final senderId = row['sender_id'] as String;
    final dbIsRead = (row['is_read'] as bool?) ?? false;
    final readByParticipant =
        currentUserLastReadAt != null &&
        currentUserId != null &&
        senderId != currentUserId &&
        !sentAt.isAfter(currentUserLastReadAt);

    return ChatMessage(
      id: row['id'] as String,
      conversationId: row['conversation_id'] as String,
      senderId: senderId,
      senderName: (row['sender_name'] as String?) ?? '',
      text: row['content'] as String,
      sentAt: sentAt,
      isRead: dbIsRead || readByParticipant,
    );
  }

  static Map<String, dynamic> messageToInsertMap(ChatMessage message) {
    return {
      if (isValidUuid(message.id)) 'id': message.id,
      'conversation_id': message.conversationId,
      'sender_id': message.senderId,
      'sender_name': message.senderName,
      'content': message.text,
      'is_read': message.isRead,
    };
  }

  static ChatConversation chatConversationFromRow(
    Map<String, dynamic> row, {
    required String currentUserId,
    List<ChatMessage> messages = const [],
  }) {
    final type = conversationTypeFromDb(row['type'] as String);
    final rawParticipants =
        (row['conversation_participants'] as List<dynamic>?) ?? const [];
    final participantRows = rawParticipants
        .whereType<Map<String, dynamic>>()
        .toList();

    Map<String, dynamic>? currentRow;
    Map<String, dynamic>? counterpartRow;
    for (final p in participantRows) {
      if (p['user_id'] == currentUserId) {
        currentRow = p;
      } else {
        counterpartRow ??= p;
      }
    }

    final counterpartId =
        (counterpartRow?['user_id'] as String?) ?? currentUserId;
    final role = peerRoleFromDb(counterpartRow?['role'] as String?, type);
    final lastReadRaw = currentRow?['last_read_at'] as String?;
    final lastReadAt = lastReadRaw == null ? null : DateTime.parse(lastReadRaw);

    final sortedMessages = List<ChatMessage>.from(messages)
      ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
    final lastMessage = sortedMessages.isEmpty ? null : sortedMessages.last;

    final unreadCount = sortedMessages.where((m) {
      if (m.senderId == currentUserId) return false;
      if (lastReadAt == null) return true;
      return m.sentAt.isAfter(lastReadAt);
    }).length;

    final subjectTitle = (row['subject_title'] as String?)?.trim();
    final counterpartName = (subjectTitle != null && subjectTitle.isNotEmpty)
        ? subjectTitle
        : role.label;

    return ChatConversation(
      id: row['id'] as String,
      customerId: currentUserId,
      counterpartId: counterpartId,
      counterpartName: counterpartName,
      role: role,
      contextId: (row['order_id'] as String?) ?? (row['subject_id'] as String?),
      contextLabel: subjectTitle ?? '',
      lastMessage: lastMessage,
      unreadCount: unreadCount,
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }
}
