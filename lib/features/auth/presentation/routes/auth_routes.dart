import 'package:flutter/widgets.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/router/feature_route_module.dart';
import '../pages/edit_profile_page.dart';
import '../pages/forgot_password_page.dart';
import '../pages/home_page.dart';
import '../pages/login_page.dart';
import '../pages/profile_page.dart';
import '../pages/register_page.dart';
import '../pages/welcome_page.dart';
import '../state/auth_controller.dart';
import '../widgets/session_gate.dart';

class AuthRoutes implements FeatureRouteModule {
  static const String welcome = '/';
  static const String login = '/login';
  static const String register = '/register';
  static const String forgotPassword = ForgotPasswordPage.route;
  static const String home = '/home';

  @override
  Map<String, WidgetBuilder> get routes => {
    welcome: (context) => const WelcomePage(),
    login: (context) => const LoginPage(),
    register: (context) => const RegisterPage(),
    forgotPassword: (context) => const ForgotPasswordPage(),
    home: (context) => SessionGate(
      title: 'Panel principal',
      builder: (context, _) =>
          HomePage(session: sl.get<AuthController>().session!),
    ),
    ProfilePage.route: (context) => const ProfilePage(),
    EditProfilePage.route: (context) => const EditProfilePage(),
  };

  @override
  Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    return null;
  }
}
