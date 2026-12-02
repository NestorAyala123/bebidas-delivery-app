import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../domain/entities/chat_conversation.dart';
import '../chat_controller_factory.dart';
import '../controllers/chat_controller.dart';
import 'chat_page.dart';

/// Bandeja de entrada del chat con comercios, proveedores y repartidores.
class ConversacionesPage extends StatefulWidget {
  final ChatController? controller;

  const ConversacionesPage({super.key, this.controller});

  @override
  State<ConversacionesPage> createState() => _ConversacionesPageState();
}

class _ConversacionesPageState extends State<ConversacionesPage> {
  late final ChatController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? buildChatController();
    _controller.addListener(_onUpdate);
    _controller.loadConversations();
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
    super.dispose();
  }

  Future<void> _open(ChatConversation conversation) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ChatPage(conversation: conversation, controller: _controller),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final conversations = _controller.conversations;
    final notification = _controller.latestNotification;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'CHAT-01 · MENSAJES',
        title: 'Mensajes',
        extraActions: [
          if (_controller.totalUnread > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: BdStatusBadge(
                  label: '${_controller.totalUnread} nuevos',
                  tone: BdStatusTone.pending,
                  compact: true,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (notification != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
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
                    child: const Text('Cerrar aviso'),
                  ),
                ),
              ),
            Expanded(
              child: _controller.isLoading && conversations.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : conversations.isEmpty
                  ? const _EmptyChats()
                  : ListView.separated(
                      padding: AppSpacing.screenPadding,
                      itemCount: conversations.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, index) {
                        final conversation = conversations[index];
                        return BdCard(
                          backgroundColor: conversation.hasUnreadMessages
                              ? AppColors.primarySoft
                              : AppColors.surface,
                          borderColor: conversation.hasUnreadMessages
                              ? AppColors.primaryBorder
                              : AppColors.border,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.md,
                          ),
                          onTap: () => _open(conversation),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: AppColors.primarySoft,
                                child: Icon(
                                  _iconForRole(conversation.role),
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      conversation.counterpartName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: conversation.hasUnreadMessages
                                          ? AppTypography.subtitle
                                          : AppTypography.bodySemibold,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      conversation.lastMessage?.text ??
                                          'Sin mensajes todavía',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.helper,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _formatTime(conversation.updatedAt),
                                    style: AppTypography.helper,
                                  ),
                                  if (conversation.hasUnreadMessages)
                                    Container(
                                      margin: const EdgeInsets.only(top: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.accent,
                                        borderRadius: AppRadius.pillBorder,
                                      ),
                                      child: Text(
                                        '${conversation.unreadCount}',
                                        style: AppTypography.label.copyWith(
                                          color: AppColors.onAccent,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _iconForRole(ChatPeerRole role) => switch (role) {
    ChatPeerRole.store => Icons.storefront,
    ChatPeerRole.eventProvider => Icons.celebration,
    ChatPeerRole.driver => Icons.delivery_dining,
    ChatPeerRole.support => Icons.support_agent,
  };

  static String _formatTime(DateTime time) {
    final now = DateTime.now();
    if (now.difference(time).inDays == 0) {
      return '${time.hour.toString().padLeft(2, '0')}:'
          '${time.minute.toString().padLeft(2, '0')}';
    }
    return '${time.day}/${time.month}';
  }
}

class _EmptyChats extends StatelessWidget {
  const _EmptyChats();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: const BdEmptyState(
          icon: Icons.forum_outlined,
          title: 'Todavía no tienes conversaciones',
          message:
              'Abre el chat desde un comercio, una ficha de servicios de '
              'eventos o una entrega en curso.',
        ),
      ),
    );
  }
}
