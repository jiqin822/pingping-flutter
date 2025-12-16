import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'services/application.dart';
import 'services/auth_service.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/login_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/main_screen.dart';

void main() {
  runApp(const PingPingApp());
}

class PingPingApp extends StatelessWidget {
  const PingPingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => Application.instance,
      child: MaterialApp(
        title: 'PingPing AI',
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: const AuthWrapper(),
        routes: {
          '/settings': (context) => const SettingsScreen(),
          '/login': (context) => const LoginScreen(),
          '/profile': (context) => const ProfileScreen(),
        },
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}

/// Wrapper widget that checks authentication and shows login screen if needed
class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isCheckingAuth = true;
  bool _isAuthenticated = false;

  @override
  void initState() {
    super.initState();
    _checkAuthentication();
  }

  Future<void> _checkAuthentication() async {
    // First check if already authenticated
    final isAuth = await AuthService.isAuthenticated();
    
    if (isAuth) {
      setState(() {
        _isAuthenticated = true;
        _isCheckingAuth = false;
      });
      return;
    }
    
    // If not authenticated, try auto-login with saved credentials
    // Note: Auto-login will likely fail due to captcha requirement,
    // but we'll show login screen with pre-filled credentials
    final hasCredentials = await AuthService.hasSavedCredentials();
    
    setState(() {
      _isAuthenticated = false;
      _isCheckingAuth = false;
    });
    
    // If credentials are saved, the login screen will pre-fill them
    // User just needs to enter the captcha
  }

  @override
  Widget build(BuildContext context) {
    if (_isCheckingAuth) {
      // Show loading screen while checking authentication
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (!_isAuthenticated) {
      // Show login screen if not authenticated
      return LoginScreen(
        onLoginSuccess: () {
          setState(() {
            _isAuthenticated = true;
          });
        },
      );
    }

    // Show main screen with tabs if authenticated
    return MainScreen();
  }
}

