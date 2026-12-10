import 'package:flutter/material.dart';

import '../../../../core/di/service_locator.dart';
import '../../../users/domain/entities/role.dart';
import '../state/auth_controller.dart';
import 'session_gate.dart';

/// Protege pantallas privadas por sesión activa y rol permitido de forma
/// reactiva frente a cambios en [AuthController].
class RoleAccessGate extends StatelessWidget {
  final String title;
  final Set<Role> allowedRoles;
  final Widget child;
  final AuthController? controller;

  const RoleAccessGate({
    super.key,
    required this.title,
    required this.allowedRoles,
    required this.child,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final auth =
        controller ??
        (sl.isRegistered<AuthController>() ? sl.get<AuthController>() : null);
    if (auth == null) return SignedOutView(title: title);

    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        if (auth.isRestoringSession) {
          return SessionRestoringView(title: title);
        }
        final identity = auth.identity;
        if (identity == null) return SignedOutView(title: title);
        if (!allowedRoles.contains(identity.rbacRole)) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No tienes permiso para acceder a esta pantalla.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        return KeyedSubtree(
          key: ValueKey('${identity.id}:${identity.rbacRole.name}'),
          child: child,
        );
      },
    );
  }
}
