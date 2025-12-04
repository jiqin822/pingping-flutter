import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/auth_service.dart';

class LoginScreen extends StatefulWidget {
  final VoidCallback? onLoginSuccess;
  
  const LoginScreen({super.key, this.onLoginSuccess});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _captchaController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  
  bool _isLoading = false;
  bool _isLoadingCaptcha = false;
  bool _obscurePassword = true;
  bool _rememberMe = true;
  String? _captchaImageBase64;
  String? _captchaId;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadSavedCredentials();
    _loadCaptcha();
  }

  Future<void> _loadSavedCredentials() async {
    final username = await AuthService.getSavedUsername();
    final password = await AuthService.getSavedPassword();
    
    if (username != null && password != null) {
      setState(() {
        _usernameController.text = username;
        _passwordController.text = password;
        _rememberMe = true;
      });
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  Future<void> _loadCaptcha() async {
    setState(() {
      _isLoadingCaptcha = true;
      _errorMessage = null;
    });

    try {
      final captcha = await AuthService.getCaptcha();
      if (captcha != null) {
        setState(() {
          _captchaImageBase64 = captcha.imageBase64;
          _captchaId = captcha.captchaId;
          _isLoadingCaptcha = false;
        });
      } else {
        setState(() {
          _errorMessage = 'Failed to load captcha. Please check server URL.';
          _isLoadingCaptcha = false;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Error loading captcha: $e';
        _isLoadingCaptcha = false;
      });
    }
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_captchaId == null || _captchaId!.isEmpty) {
      setState(() {
        _errorMessage = 'Please refresh captcha and try again.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final loginResponse = await AuthService.login(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
        captcha: _captchaController.text.trim(),
        captchaId: _captchaId!,
      );

      if (loginResponse != null && mounted) {
        // Save credentials if "Remember me" is checked
        if (_rememberMe) {
          await AuthService.saveCredentials(
            username: _usernameController.text.trim(),
            password: _passwordController.text,
            rememberMe: true,
          );
        } else {
          // Clear saved credentials if not remembering
          await AuthService.saveCredentials(
            username: _usernameController.text.trim(),
            password: '',
            rememberMe: false,
          );
        }
        
        // Login successful
        if (widget.onLoginSuccess != null) {
          widget.onLoginSuccess!();
        } else {
          // Navigate back if no callback provided
          Navigator.of(context).pop(true);
        }
      } else {
        setState(() {
          _errorMessage = 'Login failed. Please check your credentials and try again.';
          _isLoading = false;
        });
        // Refresh captcha on failed login
        _loadCaptcha();
        _captchaController.clear();
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Login error: $e';
        _isLoading = false;
      });
      // Refresh captcha on error
      _loadCaptcha();
      _captchaController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Login'),
        automaticallyImplyLeading: false, // Prevent back button
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 32),
                // App logo or title
                const Text(
                  'PingPing AI',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Please login to continue',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 48),
                
                // Username field
                TextFormField(
                  controller: _usernameController,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your username';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                
                // Password field
                TextFormField(
                  controller: _passwordController,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword ? Icons.visibility : Icons.visibility_off,
                      ),
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                    ),
                  ),
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter your password';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 8),
                
                // Remember me checkbox
                Row(
                  children: [
                    Checkbox(
                      value: _rememberMe,
                      onChanged: (value) {
                        setState(() {
                          _rememberMe = value ?? true;
                        });
                      },
                    ),
                    const Text('Remember me'),
                  ],
                ),
                const SizedBox(height: 16),
                
                // Captcha section
                const Text(
                  'Captcha',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    // Captcha image
                    Expanded(
                      flex: 2,
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: _isLoadingCaptcha
                            ? const Center(
                                child: CircularProgressIndicator(),
                              )
                            : _captchaImageBase64 != null
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: Image.memory(
                                      base64Decode(_captchaImageBase64!),
                                      fit: BoxFit.contain,
                                      errorBuilder: (context, error, stackTrace) {
                                        return const Center(
                                          child: Icon(Icons.error_outline, color: Colors.red),
                                        );
                                      },
                                    ),
                                  )
                                : const Center(
                                    child: Text('No captcha'),
                                  ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Refresh button
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: _isLoadingCaptcha ? null : _loadCaptcha,
                      tooltip: 'Refresh captcha',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                
                // Captcha input field
                TextFormField(
                  controller: _captchaController,
                  decoration: const InputDecoration(
                    labelText: 'Enter captcha',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.security),
                  ),
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.characters,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter the captcha';
                    }
                    return null;
                  },
                  onFieldSubmitted: (_) => _handleLogin(),
                ),
                const SizedBox(height: 24),
                
                // Error message
                if (_errorMessage != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      border: Border.all(color: Colors.red),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, color: Colors.red),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_errorMessage != null) const SizedBox(height: 16),
                
                // Login button
                ElevatedButton(
                  onPressed: _isLoading ? null : _handleLogin,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: Colors.blue,
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Text(
                          'Login',
                          style: TextStyle(fontSize: 16),
                        ),
                ),
                const SizedBox(height: 16),
                
                // Info text
                const Text(
                  'Note: Your password is encrypted using SM2 before sending to the server.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

