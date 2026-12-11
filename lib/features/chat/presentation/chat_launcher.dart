import 'package:flutter/material.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../auth/presentation/routes/auth_routes.dart';
import '../../auth/presentation/state/current_identity.dart';
import '../../users/domain/entities/identity_contract.dart';
import '../application/use_cases/open_inquiry_chat_use_case.dart';
import '../domain/entities/chat_conversation.dart';
import '../domain/entities/conversation.dart';
import '../domain/repositories/chat_repository.dart';
import '../domain/usecases/crear_conversacion_use_case.dart';
import '../domain/usecases/enviar_mensaje_use_case.dart';
import '../infrastructure/repositories/in_memory_chat_repository.dart';
import 'chat_controller_factory.dart';
import 'pages/chat_page.dart';
import 'routes/chat_routes.dart';

/// Punto de entrada reutilizable para abrir un chat desde otros módulos.
///
/// Los flujos autenticados (`openStoreChat`, `openServiceChat`,
/// `openOrderSupportChat`) usan siempre la identidad real del usuario
/// en sesión y el repositorio/controlador registrados en DI.
///
/// El método genérico `open` está reservado para demostraciones en memoria;
/// en producción (Supabase configurado) lo reemplaza el flujo `_launch`.
class ChatLauncher {
  ChatLauncher._();

  // ─── Flujos autenticados ──────────────────────────────────────────────────

  /// Cliente → comercio (desde el mapa o la ficha del comercio).
  static Future<void> openStoreChat(
    BuildContext context, {
    required String storeId,
    required String storeName,
  }) => _launch(
    context,
    title: storeName,
    open: (useCase, identity) => useCase.forStore(
      storeId: storeId,
      storeName: storeName,
      requester: identity,
    ),
  );

  /// Cliente → proveedor (desde la ficha del servicio para eventos).
  static Future<void> openServiceChat(
    BuildContext context, {
    required String serviceId,
    required String serviceTitle,
  }) => _launch(
    context,
    title: serviceTitle,
    open: (useCase, identity) => useCase.forService(
      serviceId: serviceId,
      serviceTitle: serviceTitle,
      requester: identity,
    ),
  );

  /// Proveedor → cliente de una consulta (desde "Mis consultas").
  static Future<void> openServiceCustomerChat(
    BuildContext context, {
    required String serviceId,
    required String serviceTitle,
    required String customerId,
    required String customerName,
  }) => _launch(
    context,
    title: '$serviceTitle · $customerName',
    open: (useCase, identity) => useCase.forServiceCustomer(
      serviceId: serviceId,
      serviceTitle: serviceTitle,
      customerId: customerId,
      requester: identity,
    ),
  );

  /// Abre el hilo order_support entre el usuario autenticado y el repartidor
  /// asignado a [orderId].
  ///
  /// Puede ser llamado tanto por el cliente como por el comercio o el
  /// repartidor; el RPC del servidor verifica que ambos participantes
  /// correspondan al pedido.
  ///
  /// No envíes [orderId] vacío ni un [driverId] que no sea el asignado:
  /// el RPC rechazará la solicitud con un error 42501.
  static Future<void> openOrderSupportChat(
    BuildContext context, {
    required String orderId,
    required String driverId,
    required String driverName,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final identity = currentIdentity();
    if (identity == null) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Inicia sesión para chatear'),
          action: SnackBarAction(
            label: 'Iniciar sesión',
            onPressed: () => Navigator.pushNamed(context, AuthRoutes.login),
          ),
        ),
      );
      return;
    }
    if (orderId.trim().isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se puede abrir el chat: pedido no identificado'),
        ),
      );
      return;
    }
    if (driverId.trim().isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No hay repartidor asignado a este pedido todavía'),
        ),
      );
      return;
    }

    final repository = sl.isRegistered<ChatRepository>()
        ? sl.get<ChatRepository>()
        : InMemoryChatRepository();

    final now = DateTime.now().toUtc();
    final otherParticipantId = identity.id == driverId ? identity.id : driverId;
    // Build both participants from their real roles.
    // The RPC will verify roles server-side.
    final result = await repository.createConversation(
      type: ConversationType.orderSupport,
      participants: [
        ConversationParticipant(
          userId: identity.id,
          role: identity.rbacRole.value,
          joinedAt: now,
        ),
        ConversationParticipant(
          userId: otherParticipantId,
          role: 'driver',
          joinedAt: now,
        ),
      ],
      orderId: orderId,
    );

    if (!context.mounted) return;
    result.fold(
      onSuccess: (conversation) => Navigator.pushNamed(
        context,
        ChatRoutes.room,
        arguments: ChatPageArguments(
          conversationId: conversation.id,
          title: driverName.isNotEmpty ? driverName : 'Repartidor',
        ),
      ),
      onFailure: (failure) =>
          messenger.showSnackBar(SnackBar(content: Text(failure.message))),
    );
  }

  /// Opens the signed-in user's inbox.
  static Future<void> openInbox(BuildContext context) =>
      Navigator.pushNamed(context, ChatRoutes.conversations);

  // ─── Flujo común autenticado ──────────────────────────────────────────────

  static Future<void> _launch(
    BuildContext context, {
    required String title,
    required Future<Result<Conversation, Failure>> Function(
      OpenInquiryChatUseCase useCase,
      IdentityContract identity,
    )
    open,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final identity = currentIdentity();
    if (identity == null) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Inicia sesión como cliente para chatear'),
          action: SnackBarAction(
            label: 'Iniciar sesión',
            onPressed: () => Navigator.pushNamed(context, AuthRoutes.login),
          ),
        ),
      );
      return;
    }
    final result = await open(sl.get<OpenInquiryChatUseCase>(), identity);
    if (!context.mounted) return;
    result.fold(
      onSuccess: (conversation) => Navigator.pushNamed(
        context,
        ChatRoutes.room,
        arguments: ChatPageArguments(
          conversationId: conversation.id,
          title: title,
        ),
      ),
      onFailure: (failure) =>
          messenger.showSnackBar(SnackBar(content: Text(failure.message))),
    );
  }

  // ─── Flujo de demostración / InMemory ─────────────────────────────────────

  /// Garantiza el hilo con [counterpartId] y abre la pantalla de chat.
  ///
  /// **Uso recomendado**: solo cuando [ChatRepository] esté en memoria
  /// (entornos de demo o tests). En producción con Supabase, usa los
  /// métodos específicos (`openStoreChat`, `openOrderSupportChat`, etc.)
  /// para que el RPC del servidor valide los participantes.
  ///
  /// Cuando se detecta Supabase configurado **y** hay una identidad real,
  /// este método intentará usar el repositorio registrado en DI para
  /// crear la conversación. Los valores [userId] y [userName] son
  /// ignorados en ese caso: se usa la identidad de la sesión activa.
  static Future<void> open(
    BuildContext context, {
    required String counterpartId,
    required String counterpartName,
    required ChatPeerRole role,
    String? contextId,
    String contextLabel = '',
    String initialMessage = '',

    /// Obsoleto en Supabase: usa la sesión activa. Se conserva para demos.
    String userId = 'customer-demo',

    /// Obsoleto en Supabase: usa la sesión activa. Se conserva para demos.
    String userName = 'Cliente',
  }) async {
    final ChatRepository repository = sl.isRegistered<ChatRepository>()
        ? sl.get<ChatRepository>()
        : InMemoryChatRepository();

    // In production (non-InMemory), use the real authenticated identity.
    final effectiveIdentity = currentIdentity();
    final effectiveUserId =
        (repository is! InMemoryChatRepository && effectiveIdentity != null)
        ? effectiveIdentity.id
        : userId;
    final effectiveUserName =
        (repository is! InMemoryChatRepository && effectiveIdentity != null)
        ? effectiveIdentity.displayName
        : userName;

    final now = DateTime.now();
    final conversation = ChatConversation(
      id: 'conv-$counterpartId-${contextId ?? 'general'}',
      customerId: effectiveUserId,
      counterpartId: counterpartId,
      counterpartName: counterpartName,
      role: role,
      contextId: contextId,
      contextLabel: contextLabel,
      updatedAt: now,
    );

    final ensured = await CrearConversacionUseCase(repository)(conversation);
    final saved = ensured.dataOrNull ?? conversation;

    if (initialMessage.trim().isNotEmpty) {
      await EnviarMensajeUseCase(repository)(
        conversationId: saved.id,
        senderId: effectiveUserId,
        senderName: effectiveUserName,
        text: initialMessage,
      );
    }

    if (!context.mounted) return;

    // For non-InMemory repos, navigate via named route so the full DI-backed
    // ChatController handles Realtime subscriptions correctly.
    if (repository is! InMemoryChatRepository) {
      Navigator.pushNamed(
        context,
        ChatRoutes.room,
        arguments: ChatPageArguments(
          conversationId: saved.id,
          title: counterpartName,
        ),
      );
      return;
    }

    // InMemory demo path: use a local controller (no Realtime needed).
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ChatPage(
          conversation: saved,
          controller: buildChatController(
            repository: repository,
            userId: effectiveUserId,
            userName: effectiveUserName,
          ),
        ),
      ),
    );
  }

  // ─── Utilidades ───────────────────────────────────────────────────────────

  /// Mensaje de sistema con el resumen de una consulta de evento.
  static String buildConsultationMessage({
    required String serviceTitle,
    required String eventDate,
    required int guestCount,
    required String location,
  }) {
    return 'Hola, envié una consulta para "$serviceTitle" el $eventDate '
        'para $guestCount invitados en $location. ¿Podemos coordinar detalles?';
  }
}
