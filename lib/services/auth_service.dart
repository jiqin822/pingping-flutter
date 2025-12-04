import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';
import 'sm2_encryption.dart';

class LoginResponse {
  final String token;
  final int expire; // Expiration time in seconds
  final String? clientHash;

  LoginResponse({
    required this.token,
    required this.expire,
    this.clientHash,
  });

  factory LoginResponse.fromJson(Map<String, dynamic> json) {
    return LoginResponse(
      token: json['token'] as String,
      expire: json['expire'] as int,
      clientHash: json['clientHash'] as String?,
    );
  }
}

class CaptchaResponse {
  final String captchaId;
  final String imageBase64; // Base64 encoded captcha image

  CaptchaResponse({
    required this.captchaId,
    required this.imageBase64,
  });

  factory CaptchaResponse.fromJson(Map<String, dynamic> json) {
    return CaptchaResponse(
      captchaId: json['captchaId'] as String? ?? json['id'] as String? ?? '',
      imageBase64: json['image'] as String? ?? json['imageBase64'] as String? ?? '',
    );
  }
}

class AuthService {
  static const String _tokenKey = 'authToken';
  static const String _tokenExpireKey = 'authTokenExpire';
  static const String _usernameKey = 'username';
  static const String _savedPasswordKey = 'savedPassword';
  static const String _rememberMeKey = 'rememberMe';
  
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  /// Get the base server URL (HTTP, not WebSocket)
  static Future<String> _getBaseServerURL() async {
    final prefs = await SharedPreferences.getInstance();
    final wsUrl = prefs.getString('serverURL') ?? 'ws://192.168.86.174:8000/xiaozhi/v1/';
    
    // Convert WebSocket URL to HTTP URL
    final uri = Uri.parse(wsUrl);
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    
    // Registration API is typically on port 8002
    // If WebSocket is on 8000, use 8002 for HTTP API
    final port = uri.port == 8000 ? 8002 : uri.port;
    
    return '$scheme://${uri.host}:$port';
  }

  /// Step 1: Get SM2 public key for encryption
  /// GET /pingping/user/pub-config
  /// Does not require authentication (anonymous endpoint)
  /// Returns: { "code": 0, "data": { "sm2PublicKey": "...", ... } }
  static Future<String?> getSM2PublicKey() async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/user/pub-config');
      
      print("Fetching SM2 public key from: GET $url");
      
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
        },
      );
      
      print("Public key response status: ${response.statusCode}");
      print("Public key response body: ${response.body}");
      
      if (response.statusCode == 200) {
        try {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          
          // Handle response format: { "code": 0, "data": { "sm2PublicKey": "...", ... } }
          if (json['code'] == 0 && json['data'] != null) {
            final data = json['data'];
            if (data is Map<String, dynamic>) {
              // Look for sm2PublicKey in the data object
              if (data['sm2PublicKey'] != null) {
                return data['sm2PublicKey'] as String;
              }
              // Fallback to other possible field names
              if (data['publicKey'] != null) {
                return data['publicKey'] as String;
              }
            } else if (data is String) {
              // Direct string response
              return data;
            }
          } else if (json['sm2PublicKey'] != null) {
            // Direct sm2PublicKey in root
            return json['sm2PublicKey'] as String;
          } else if (json['publicKey'] != null) {
            // Direct publicKey in root
            return json['publicKey'] as String;
          }
        } catch (e) {
          print("Failed to parse public key response: $e");
          return null;
        }
      } else {
        print("Failed to fetch public key: ${response.statusCode} - ${response.body}");
        return null;
      }
      
      print("No public key found in response");
      return null;
    } catch (e) {
      print("Error fetching SM2 public key: $e");
      return null;
    }
  }

  /// Step 2: Get captcha image
  /// GET /pingping/user/captcha?uuid={uuid}
  /// Returns: Binary image data
  static Future<CaptchaResponse?> getCaptcha() async {
    try {
      final baseUrl = await _getBaseServerURL();
      
      // Generate UUID for captcha request
      final uuid = const Uuid().v4();
      final url = Uri.parse('$baseUrl/pingping/user/captcha').replace(queryParameters: {
        'uuid': uuid,
      });
      
      print("Fetching captcha from: GET $url");
      
      final response = await http.get(
        url,
        headers: {
          'Accept': 'image/*', // Accept image content
        },
      );
      
      print("Captcha response status: ${response.statusCode}");
      print("Captcha response content-type: ${response.headers['content-type']}");
      print("Captcha response body length: ${response.bodyBytes.length} bytes");
      
      if (response.statusCode == 200) {
        // Convert binary image to base64 for display
        final imageBase64 = base64Encode(response.bodyBytes);
        
        return CaptchaResponse(
          captchaId: uuid,
          imageBase64: imageBase64,
        );
      } else {
        print("Failed to fetch captcha: ${response.statusCode} - ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error fetching captcha: $e");
      return null;
    }
  }

  /// SM2 encryption using proper SM2 algorithm
  static String _sm2Encrypt(String plaintext, String publicKey) {
    try {
      // Use SM2Encryption utility to encrypt the plaintext
      return SM2Encryption.encrypt(publicKey, plaintext);
    } catch (e) {
      print("SM2 encryption error: $e");
      throw Exception('Failed to encrypt password with SM2: $e');
    }
  }

  /// Save username and password for auto-login
  static Future<void> saveCredentials({
    required String username,
    required String password,
    bool rememberMe = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_usernameKey, username);
    await prefs.setBool(_rememberMeKey, rememberMe);
    
    if (rememberMe) {
      // Save password securely
      await _secureStorage.write(key: _savedPasswordKey, value: password);
    } else {
      // Clear saved password if not remembering
      await _secureStorage.delete(key: _savedPasswordKey);
    }
  }

  /// Get saved username
  static Future<String?> getSavedUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_usernameKey);
  }

  /// Get saved password
  static Future<String?> getSavedPassword() async {
    final prefs = await SharedPreferences.getInstance();
    final rememberMe = prefs.getBool(_rememberMeKey) ?? false;
    if (!rememberMe) {
      return null;
    }
    return await _secureStorage.read(key: _savedPasswordKey);
  }

  /// Check if saved credentials exist (for pre-filling login form)
  /// Note: Full auto-login is not possible due to captcha requirement
  /// This method just checks if credentials are available
  static Future<bool> hasSavedCredentials() async {
    final username = await getSavedUsername();
    final password = await getSavedPassword();
    return username != null && username.isNotEmpty && 
           password != null && password.isNotEmpty;
  }

  /// Step 3: Login with username, password, and captcha
  /// POST /pingping/user/login
  static Future<LoginResponse?> login({
    required String username,
    required String password,
    required String captcha,
    required String captchaId,
    bool shouldSaveCredentials = false,
  }) async {
    try {
      // Step 1: Get SM2 public key
      final publicKey = await getSM2PublicKey();
      if (publicKey == null || publicKey.isEmpty) {
        throw Exception('Failed to get SM2 public key from server');
      }

      // Step 2: Combine captcha + password and encrypt with SM2
      final combinedPassword = '$captcha$password';
      final encryptedPassword = _sm2Encrypt(combinedPassword, publicKey);

      // Step 3: Send login request
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/user/login');
      
      print("Logging in: username=$username, captchaId=$captchaId");
      print("POST $url");
      
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'username': username,
          'password': encryptedPassword,
          'captchaId': captchaId,
        }),
      );

      print("Login response status: ${response.statusCode}");
      print("Login response body: ${response.body}");

      if (response.statusCode == 200) {
        try {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          
          if (json['code'] == 0 && json['data'] != null) {
            final data = json['data'] as Map<String, dynamic>;
            final loginResponse = LoginResponse.fromJson(data);
            
            // Save token and expiration
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(_tokenKey, loginResponse.token);
            await prefs.setInt(_tokenExpireKey, loginResponse.expire);
            await prefs.setString(_usernameKey, username);
            
            // Save credentials if requested
            if (shouldSaveCredentials) {
              await AuthService.saveCredentials(
                username: username,
                password: password,
                rememberMe: true,
              );
            }
            
            print("Login successful. Token saved.");
            return loginResponse;
          } else {
            print("Login failed: ${json['message'] ?? 'Unknown error'}");
            return null;
          }
        } catch (e) {
          print("Failed to parse login response: $e");
          return null;
        }
      } else {
        print("Login failed: ${response.statusCode} - ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error during login: $e");
      rethrow;
    }
  }

  /// Check if user is authenticated (has valid token)
  static Future<bool> isAuthenticated() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenKey);
    
    if (token == null || token.isEmpty) {
      return false;
    }
    
    // Check if token is expired
    final expireTimestamp = prefs.getInt(_tokenExpireKey);
    if (expireTimestamp != null) {
      // Calculate expiration time (expire is in seconds from login time)
      // We need to store the login timestamp to check expiration
      // For now, just check if token exists
      // TODO: Implement proper expiration checking
    }
    
    return true;
  }

  /// Get stored auth token
  static Future<String?> getAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  /// Get stored username
  static Future<String?> getUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_usernameKey);
  }

  /// Logout (clear stored token and optionally credentials)
  static Future<void> logout({bool clearCredentials = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_tokenExpireKey);
    
    if (clearCredentials) {
      await prefs.remove(_usernameKey);
      await prefs.setBool(_rememberMeKey, false);
      await _secureStorage.delete(key: _savedPasswordKey);
    }
  }
}

