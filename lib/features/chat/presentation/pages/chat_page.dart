import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../auth/presentation/widgets/session_gate.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../application/dtos/chat_dtos.dart';
import '../../application/use_cases/mark_conversation_read_use_case.dart';
import '../../application/use_cases/send_message_use_case.dart';
import '../../application/use_cases/watch_messages_use_case.dart';
import '../../domain/entities/chat_conversation.dart';
import '../../domain/entities/chat_message.dart';
import '../chat_controller_factory.dart';
import '../controllers/chat_controller.dart';

class ChatPageArguments {
  final String conversationId;
  final String title;

  const ChatPageArguments({required this.conversationId, required this.title});
}

/// Pantalla de chat que soporta tanto el flujo de sesión autenticada con
/// [arguments] como el flujo modular reactivo con [conversation] y [controller].
class ChatPage extends StatelessWidget {
  final ChatPageArguments? arguments;
  final ChatConversation? conversation;
  final ChatController? controller;

  const ChatPage({
    super.key,
    this.arguments,
    this.conversation,
    this.controller,
  }) : assert(
         arguments != null || conversation != null,
         'Debe proporcionar arguments o conversation',
       );

  @override
  Widget build(BuildContext context) {
    if (arguments != null) {
      return SessionGate(
        title: arguments!.title,
        builder: (context, identity) =>
            _ChatRoom(arguments: arguments!, requester: identity),
      );
    }

    return _ChatConversationRoom(
      conversation: conversation!,
      controller: controller,
    );
  }
}

// =============================================================================
// Modo 1: Flujo con SessionGate (HEAD / Auth-Users-Chat)
// =============================================================================

class _ChatRoom extends StatefulWidget {
  final ChatPageArguments arguments;
  final IdentityContract requester;

  const _ChatRoom({required this.arguments, required this.requester});

  @override
  State<_ChatRoom> createState() => _ChatRoomState();
}

class _ChatRoomState extends State<_ChatRoom> {
  final _input = TextEditingController();
  Stream<List<ChatMessage>>? _messages;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final result = await sl.get<WatchMessagesUseCase>()(
      widget.arguments.conversationId,
      requester: widget.requester,
    );
    if (!mounted) return;
    setState(() {
      _messages = result.dataOrNull?.map((messages) {
        _markRead();
        return messages;
      });
      _error = result.failureOrNull?.message;
    });
  }

  void _markRead() {
    if (!sl.isRegistered<MarkConversationReadUseCase>()) return;
    sl.get<MarkConversationReadUseCase>()(
      widget.arguments.conversationId,
      requester: widget.requester,
    );
  }

  Future<void> _send() async {
    if (_sending || _input.text.trim().isEmpty) return;
    setState(() => _sending = true);
    final result = await sl.get<SendMessageUseCase>()(
      SendMessageRequest(
        conversationId: widget.arguments.conversationId,
        senderId: widget.requester.id,
        text: _input.text,
      ),
      requester: widget.requester,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    result.fold(
      onSuccess: (_) => _input.clear(),
      onFailure: (failure) =>
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(failure.message))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.requester.id;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'CHAT-02 · CONVERSACIÓN',
        title: widget.arguments.title,
      ),
      body: _error != null
          ? _ChatStatus(
              icon: Icons.error_outline,
              title: 'No se pudo abrir la conversación',
              message: _error!,
              actionLabel: 'Intentar de nuevo',
              onAction: _open,
            )
          : _messages == null
          ? const _ChatStatus(
              loading: true,
              title: 'Cargando conversación',
              message: 'Un momento, estamos buscando tus mensajes.',
            )
          : Column(
              children: [
                Expanded(
                  child: StreamBuilder<List<ChatMessage>>(
                    stream: _messages,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return _ChatStatus(
                          icon: Icons.cloud_off_outlined,
                          title: 'No se pudieron cargar los mensajes',
                          message: 'Revisa tu conexión e inténtalo de nuevo.',
                          actionLabel: 'Actualizar',
                          onAction: _open,
                        );
                      }
                      final messages = snapshot.data ?? const [];
                      if (messages.isEmpty) {
                        return const _ChatStatus(
                          icon: Icons.chat_bubble_outline,
                          title: 'Aún no hay mensajes',
                          message: 'Escribe el primer mensaje',
                        );
                      }
                      return ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.lg,
                          AppSpacing.lg,
                          AppSpacing.xl,
                        ),
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final message = messages[messages.length - 1 - index];
                          return _Bubble(
                            message: message,
                            mine: message.senderId == myId,
                          );
                        },
                      );
                    },
                  ),
                ),
                _Composer(controller: _input, sending: _sending, onSend: _send),
              ],
            ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;
  final bool mine;

  const _Bubble({required this.message, required this.mine});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md + 2,
          vertical: AppSpacing.sm + 2,
        ),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        decoration: BoxDecoration(
          color: mine ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(AppRadius.card),
            topRight: const Radius.circular(AppRadius.card),
            bottomLeft: Radius.circular(mine ? AppRadius.card : 4),
            bottomRight: Radius.circular(mine ? 4 : AppRadius.card),
          ),
          border: mine ? null : Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              message.text,
              style: AppTypography.body.copyWith(
                color: mine ? AppColors.onPrimary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _time(message.sentAt),
              style: AppTypography.helper.copyWith(
                fontSize: 10,
                color: mine
                    ? AppColors.onPrimary.withValues(alpha: 0.8)
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;
  final String hintText;

  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
    this.hintText = 'Escribe un mensaje',
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: !sending,
                minLines: 1,
                maxLines: 4,
                maxLength: SendMessageUseCase.maxLength,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: hintText,
                  counterText: '',
                  filled: true,
                  fillColor: AppColors.surfaceMuted,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.pillBorder,
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: AppRadius.pillBorder,
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: AppRadius.pillBorder,
                    borderSide: const BorderSide(color: AppColors.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
              ),
              onPressed: sending ? null : onSend,
              icon: sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.onPrimary,
                      ),
                    )
                  : const Icon(Icons.send),
              tooltip: sending ? 'Enviando mensaje' : 'Enviar',
            ),
          ],
        ),
      ),
    ),
  );
}

String _time(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

// =============================================================================
// Modo 2: Flujo reactivo con ChatController (Ubicación & Servicios)
// =============================================================================

class _ChatConversationRoom extends StatefulWidget {
  final ChatConversation conversation;
  final ChatController? controller;

  const _ChatConversationRoom({required this.conversation, this.controller});

  @override
  State<_ChatConversationRoom> createState() => _ChatConversationRoomState();
}

class _ChatConversationRoomState extends State<_ChatConversationRoom> {
  late final ChatController _controller;
  late final bool _ownsController;
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? buildChatController();

    _controller.addListener(_onUpdate);
    if (_ownsController) {
      _controller.loadConversations();
    }
    _controller.openConversation(widget.conversation);
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onUpdate);
    if (_ownsController) {
      _controller.dispose();
    }
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;

    final sent = await _controller.sendMessage(text);
    if (sent) {
      _textController.clear();
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = _controller.messages;
    final notification = _controller.latestNotification;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: widget.conversation.role.label,
        title: widget.conversation.counterpartName,
        extraActions: [
          IconButton(
            tooltip: 'Simular mensaje entrante',
            icon: const Icon(
              Icons.mark_unread_chat_alt_outlined,
              size: AppSizes.iconMd,
            ),
            onPressed: _controller.simulateIncomingMessage,
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.conversation.contextLabel.trim().isNotEmpty)
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: AppColors.primarySoft,
                border: Border(
                  bottom: BorderSide(color: AppColors.primaryBorder),
                ),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: Text(
                widget.conversation.contextLabel,
                style: AppTypography.helper.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (notification != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                0,
              ),
              child: BdFeedbackBanner(
                tone: BdFeedbackTone.warning,
                icon: Icons.notifications_active_outlined,
                title: notification.title,
                message: notification.body,
                action: TextButton(
                  onPressed: _controller.dismissNotification,
                  child: const Text('Entendido'),
                ),
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? _ChatStatus(
                    icon: Icons.forum_outlined,
                    title: 'Inicia la conversación',
                    message:
                        'Escribe el primer mensaje para coordinar con '
                        '${widget.conversation.counterpartName}.',
                  )
                : ListView.builder(
                    controller: _scrollController,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.lg,
                      AppSpacing.lg,
                      AppSpacing.xl,
                    ),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[messages.length - 1 - index];
                      final isMine = message.senderId == _controller.userId;
                      return _MessageBubble(message: message, isMine: isMine);
                    },
                  ),
          ),
          if (_controller.errorMessage != null)
            _ChatErrorNotice(message: _controller.errorMessage!),
          SafeArea(
            top: false,
            child: _Composer(
              controller: _textController,
              sending: _controller.isSending,
              onSend: _send,
              hintText: 'Escribe un mensaje...',
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatStatus extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String message;
  final bool loading;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _ChatStatus({
    this.icon,
    required this.title,
    required this.message,
    this.loading = false,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Center(
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: AppColors.primary),
              const SizedBox(height: AppSpacing.md),
              Text(title, style: AppTypography.subtitle),
              const SizedBox(height: AppSpacing.xs),
              Text(
                message,
                textAlign: TextAlign.center,
                style: AppTypography.helper,
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BdEmptyState(
                icon: icon ?? Icons.chat_bubble_outline,
                title: title,
                message: message,
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: AppSpacing.md),
                BdSecondaryButton(
                  onPressed: onAction,
                  icon: Icons.refresh,
                  label: actionLabel!,
                  fullWidth: false,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatErrorNotice extends StatelessWidget {
  final String message;

  const _ChatErrorNotice({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        0,
      ),
      child: BdFeedbackBanner(tone: BdFeedbackTone.error, message: message),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMine;

  const _MessageBubble({required this.message, required this.isMine});

  @override
  Widget build(BuildContext context) {
    final time =
        '${message.sentAt.hour.toString().padLeft(2, '0')}:'
        '${message.sentAt.minute.toString().padLeft(2, '0')}';

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md + 2,
          vertical: AppSpacing.sm + 2,
        ),
        decoration: BoxDecoration(
          color: isMine ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(AppRadius.card),
            topRight: const Radius.circular(AppRadius.card),
            bottomLeft: Radius.circular(isMine ? AppRadius.card : 4),
            bottomRight: Radius.circular(isMine ? 4 : AppRadius.card),
          ),
          border: isMine ? null : Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: isMine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (!isMine && message.senderName.isNotEmpty)
              Text(
                message.senderName,
                style: AppTypography.label.copyWith(
                  fontSize: 10,
                  color: AppColors.primary,
                ),
              ),
            Text(
              message.text,
              style: AppTypography.body.copyWith(
                color: isMine ? AppColors.onPrimary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              time,
              style: AppTypography.helper.copyWith(
                fontSize: 10,
                color: isMine
                    ? AppColors.onPrimary.withValues(alpha: 0.8)
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
