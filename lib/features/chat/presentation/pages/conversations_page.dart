import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_avatar.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../auth/presentation/widgets/session_gate.dart';
import '../../../users/application/use_cases/list_contacts_use_case.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../application/dtos/chat_dtos.dart';
import '../../application/use_cases/create_conversation_use_case.dart';
import '../../application/use_cases/list_conversations_use_case.dart';
import '../../application/use_cases/watch_unread_messages_use_case.dart';
import '../../domain/entities/conversation.dart';
import '../../domain/services/conversation_policy.dart';
import '../routes/chat_routes.dart';
import 'chat_page.dart';

class ConversationsPage extends StatelessWidget {
  const ConversationsPage({super.key});

  @override
  Widget build(BuildContext context) => SessionGate(
    title: 'Mensajes',
    builder: (context, identity) => _ConversationsView(requester: identity),
  );
}

class _ConversationsView extends StatefulWidget {
  final IdentityContract requester;

  const _ConversationsView({required this.requester});

  @override
  State<_ConversationsView> createState() => _ConversationsViewState();
}

class _ConversationsViewState extends State<_ConversationsView> {
  List<ConversationSummary>? _items;
  String? _errorMessage;
  StreamSubscription<UnreadMessages>? _changes;

  @override
  void initState() {
    super.initState();
    _reload();
    // New messages or reads elsewhere refresh the inbox in place.
    _changes = sl
        .get<WatchUnreadMessagesUseCase>()(requester: widget.requester)
        .dataOrNull
        ?.skip(1)
        .listen((_) => _reload());
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final result = await sl.get<ListConversationsUseCase>()(
      requester: widget.requester,
    );
    if (!mounted) return;
    setState(() {
      _items = result.dataOrNull ?? _items;
      _errorMessage = result.failureOrNull?.message;
    });
  }

  Future<void> _openRoom(String conversationId, String title) async {
    await Navigator.pushNamed(
      context,
      ChatRoutes.room,
      arguments: ChatPageArguments(
        conversationId: conversationId,
        title: title,
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _startConversation() async {
    final requester = widget.requester;
    final contacts = await sl.get<ListContactsUseCase>()(requester: requester);
    if (!mounted) return;
    // Only people this role is allowed to talk to (see ConversationPolicy).
    final list = (contacts.dataOrNull ?? const <IdentityContract>[])
        .where(
          (c) => ConversationPolicy.canTalkDirectly(
            requester.rbacRole,
            c.rbacRole,
          ),
        )
        .toList();
    final selected = await showModalBottomSheet<IdentityContract>(
      context: context,
      builder: (context) => SafeArea(
        child: list.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No hay usuarios con los que puedas conversar'),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(title: Text('Conversar con')),
                  for (final contact in list)
                    ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(contact.displayName),
                      subtitle: Text(_roleLabel(contact.role)),
                      onTap: () => Navigator.pop(context, contact),
                    ),
                ],
              ),
      ),
    );
    if (selected == null || !mounted) return;

    final now = DateTime.now();
    final result = await sl.get<CreateConversationUseCase>()(
      CreateConversationRequest(
        type: ConversationType.direct,
        participants: [
          ConversationParticipant(
            userId: requester.id,
            role: requester.rbacRole.value,
            joinedAt: now,
          ),
          ConversationParticipant(
            userId: selected.id,
            role: selected.rbacRole.value,
            joinedAt: now,
          ),
        ],
      ),
      requester: requester,
    );
    if (!mounted) return;
    result.fold(
      onSuccess: (conversation) =>
          _openRoom(conversation.id, selected.displayName),
      onFailure: (failure) =>
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(failure.message))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = sl.isRegistered<AuthController>()
        ? sl.get<AuthController>().session
        : null;
    final showBottomBar =
        session != null &&
        (session.user.isClient || session.user.isEventProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'CHAT-01 · TUS CONVERSACIONES',
        title: 'Mensajes',
      ),
      bottomNavigationBar: showBottomBar
          ? RoleBottomBar(session: session, currentTab: RoleNavTab.chat)
          : null,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _startConversation,
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        icon: const Icon(Icons.add_comment_outlined),
        label: const Text('Nueva conversación'),
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    final items = _items;
    if (items == null) {
      if (_errorMessage != null) {
        return _InboxStatus(
          icon: Icons.cloud_off_outlined,
          title: 'No se pudieron cargar tus mensajes',
          message: _errorMessage!,
          actionLabel: 'Intentar de nuevo',
          onAction: _reload,
        );
      }
      return const _InboxStatus(
        loading: true,
        title: 'Cargando conversaciones',
        message: 'Enseguida verás tus mensajes aquí.',
      );
    }
    if (items.isEmpty) {
      return _InboxStatus(
        icon: Icons.forum_outlined,
        title: 'Aún no tienes conversaciones',
        message: 'Inicia un chat para coordinar pedidos o resolver dudas.',
        actionLabel: 'Nueva conversación',
        onAction: _startConversation,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        96,
      ),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) => _ConversationTile(
        item: items[index],
        myId: widget.requester.id,
        onTap: () =>
            _openRoom(items[index].conversation.id, items[index].title),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  final ConversationSummary item;
  final String myId;
  final VoidCallback onTap;

  const _ConversationTile({
    required this.item,
    required this.myId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final unread = item.unreadCount;
    final last = item.lastMessage;
    final preview = last == null
        ? item.kindLabel
        : '${last.senderId == myId ? 'Tú: ' : ''}${last.text}';
    return BdCard(
      backgroundColor: unread > 0 ? AppColors.primarySoft : AppColors.surface,
      borderColor: unread > 0 ? AppColors.primaryBorder : AppColors.border,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      onTap: onTap,
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              BdAvatar(name: item.title, size: AppSizes.avatarMd),
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Icon(
                    _kindIcon(item.conversation.type),
                    size: 12,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: unread > 0
                      ? AppTypography.subtitle
                      : AppTypography.bodySemibold,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.helper.copyWith(
                    color: unread > 0
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                    fontWeight: unread > 0
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (last != null)
                Text(_shortTime(last.sentAt), style: AppTypography.helper),
              if (unread > 0) ...[
                const SizedBox(height: 6),
                Semantics(
                  label: '$unread sin leer',
                  child: Badge(
                    backgroundColor: AppColors.accent,
                    label: Text('$unread'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _InboxStatus extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String message;
  final bool loading;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _InboxStatus({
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
                style: AppTypography.helper,
                textAlign: TextAlign.center,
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
          constraints: const BoxConstraints(maxWidth: 380),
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
                BdPrimaryButton(
                  onPressed: onAction,
                  icon: Icons.add_comment_outlined,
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

String _shortTime(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

IconData _kindIcon(ConversationType type) => switch (type) {
  ConversationType.storeInquiry => Icons.storefront_outlined,
  ConversationType.serviceInquiry => Icons.celebration_outlined,
  ConversationType.orderSupport => Icons.receipt_long_outlined,
  ConversationType.direct => Icons.chat_outlined,
};

String _roleLabel(UserRole role) => switch (role) {
  UserRole.client => 'Cliente',
  UserRole.store => 'Comercio',
  UserRole.driver => 'Repartidor',
  UserRole.eventProvider => 'Proveedor de eventos',
};
