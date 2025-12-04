import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:uuid/uuid.dart';

class WebSocketProtocol {
  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  bool _isConnected = false;
  final List<Function(bool)> _connectionListeners = [];
  Timer? _reconnectTimer;
  bool _shouldReconnect = true;
  int _reconnectAttempts = 0;
  static const int _maxReconnectAttempts = 10;
  static const Duration _reconnectDelay = Duration(seconds: 2);
  
  Function(Uint8List)? onIncomingAudio;
  Function(Map<String, dynamic>)? onIncomingJSON;
  
  bool get isConnected => _isConnected;
  
  void addConnectionListener(Function(bool) listener) {
    _connectionListeners.add(listener);
  }
  
  void _notifyConnectionListeners(bool connected) {
    for (var listener in _connectionListeners) {
      listener(connected);
    }
  }
  
  Future<String> _getServerURL() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('serverURL') ?? 'wss://xiaozhi.me/ws';
  }
  
  Future<String> _getDeviceId() async {
    // Use MAC address as device-id (server looks up device by MAC address)
    // This matches the server's expectation that device-id is the MAC address
    return await _getDeviceMac();
  }
  
  Future<String> _getDeviceName() async {
    final prefs = await SharedPreferences.getInstance();
    String? deviceName = prefs.getString('deviceName');
    if (deviceName == null || deviceName.isEmpty || deviceName == 'Flutter Device') {
      // Get real device name if not set
      final deviceInfo = DeviceInfoPlugin();
      try {
        if (await deviceInfo.iosInfo.then((_) => true).catchError((_) => false)) {
          final iosInfo = await deviceInfo.iosInfo;
          deviceName = iosInfo.name;
        } else {
          final androidInfo = await deviceInfo.androidInfo;
          deviceName = androidInfo.model ?? androidInfo.device ?? 'Android Device';
        }
        if (deviceName != null && deviceName.isNotEmpty) {
          await prefs.setString('deviceName', deviceName);
        }
      } catch (e) {
        print("Error getting device name: $e");
      }
    }
    return deviceName ?? 'Flutter Device';
  }
  
  Future<String> _getDeviceMac() async {
    final prefs = await SharedPreferences.getInstance();
    String? deviceMac = prefs.getString('deviceMac');
    if (deviceMac == null || deviceMac.isEmpty || deviceMac == 'AA:BB:CC:DD:EE:FF') {
      // Generate MAC address from device identifier if not set
      final deviceInfo = DeviceInfoPlugin();
      try {
        if (await deviceInfo.iosInfo.then((_) => true).catchError((_) => false)) {
          final iosInfo = await deviceInfo.iosInfo;
          final identifier = iosInfo.identifierForVendor;
          if (identifier != null) {
            deviceMac = _generateMacFromIdentifier(identifier);
            await prefs.setString('deviceMac', deviceMac);
          }
        } else {
          final androidInfo = await deviceInfo.androidInfo;
          deviceMac = _generateMacFromIdentifier(androidInfo.id);
          await prefs.setString('deviceMac', deviceMac);
        }
      } catch (e) {
        print("Error generating MAC address: $e");
      }
      
      // Fallback if generation failed
      if (deviceMac == null || deviceMac.isEmpty) {
        deviceMac = 'AA:BB:CC:DD:EE:FF';
      }
    }
    return deviceMac;
  }
  
  /// Generate a MAC address-like string from device identifier
  /// Format: AA:BB:CC:DD:EE:FF (6 pairs of hex digits)
  String _generateMacFromIdentifier(String identifier) {
    // Remove dashes and take first 12 characters
    final cleanId = identifier.replaceAll('-', '').replaceAll(':', '');
    if (cleanId.length >= 12) {
      final mac = cleanId.substring(0, 12);
      // Format as MAC address: AA:BB:CC:DD:EE:FF
      return '${mac[0]}${mac[1]}:${mac[2]}${mac[3]}:${mac[4]}${mac[5]}:${mac[6]}${mac[7]}:${mac[8]}${mac[9]}:${mac[10]}${mac[11]}'.toUpperCase();
    }
    // Fallback: pad with zeros if needed
    final padded = cleanId.padRight(12, '0').substring(0, 12);
    return '${padded[0]}${padded[1]}:${padded[2]}${padded[3]}:${padded[4]}${padded[5]}:${padded[6]}${padded[7]}:${padded[8]}${padded[9]}:${padded[10]}${padded[11]}'.toUpperCase();
  }
  
  Future<String> _getClientId() async {
    final prefs = await SharedPreferences.getInstance();
    String? clientId = prefs.getString('clientId');
    if (clientId == null) {
      clientId = const Uuid().v4();
      await prefs.setString('clientId', clientId);
    }
    return clientId;
  }
  
  Future<String?> _getAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('authToken');
  }
  
  Future<void> connect() async {
    // Ensure we're set up for reconnection
    _shouldReconnect = true;
    
    try {
      final serverURL = await _getServerURL();
      final deviceId = await _getDeviceId();
      final clientId = await _getClientId();
      final authToken = await _getAuthToken();
      
      final uri = Uri.parse(serverURL);
      
      // Build WebSocket URI with query parameters matching server expectations
      // (from test_page.html: authorization, device-id, client-id)
      final queryParams = <String, String>{
        'device-id': deviceId,
        'client-id': clientId,
      };
      
      if (authToken != null) {
        // Add Bearer token as authorization parameter
        final bearerToken = authToken.startsWith('Bearer ') 
            ? authToken 
            : 'Bearer $authToken';
        queryParams['authorization'] = bearerToken;
      }
      
      final wsUri = uri.replace(queryParameters: queryParams);
      
      _channel = WebSocketChannel.connect(wsUri);
      
      // Send custom headers via initial message or connection setup
      // Since web_socket_channel doesn't support custom headers directly,
      // we'll send them in the hello message
      
      _subscription = _channel!.stream.listen(
        (message) {
          _handleMessage(message);
          // Reset reconnect attempts on successful message
          _reconnectAttempts = 0;
        },
        onError: (error) {
          print("WebSocket error: $error");
          _isConnected = false;
          _notifyConnectionListeners(false);
          _scheduleReconnect();
        },
        onDone: () {
          print("WebSocket connection closed");
          _isConnected = false;
          _notifyConnectionListeners(false);
          _scheduleReconnect();
        },
        cancelOnError: false,
      );
      
      _isConnected = true;
      _reconnectAttempts = 0; // Reset on successful connection
      _notifyConnectionListeners(true);
      
      // Send hello message to server after connection is established
      // This triggers the server to send back its hello response with agent info
      _sendHello(deviceId, clientId);
    } catch (e) {
      print("Failed to connect: $e");
      _isConnected = false;
      _notifyConnectionListeners(false);
    }
  }
  
  Future<void> _sendHello(String deviceId, String clientId) async {
    final deviceName = await _getDeviceName();
    final deviceMac = await _getDeviceMac();
    final authToken = await _getAuthToken();
    
    // Hello message format matching server expectations (from test_page.html)
    final helloMessage = {
      'type': 'hello',
      'device_id': deviceId,
      'device_name': deviceName,
      'device_mac': deviceMac,
      if (authToken != null) 'token': authToken,
      'features': {
        'mcp': true,
      },
    };
    
    sendText(jsonEncode(helloMessage));
  }
  
  void disconnect() {
    _shouldReconnect = false; // Don't reconnect if manually disconnected
    _reconnectTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _channel = null;
    _subscription = null;
    _isConnected = false;
    _notifyConnectionListeners(false);
  }
  
  /// Check connection and reconnect if needed
  Future<void> ensureConnected() async {
    if (!_isConnected) {
      print("Connection lost, reconnecting...");
      _shouldReconnect = true;
      _reconnectAttempts = 0; // Reset attempts for manual reconnection
      await connect();
    }
  }
  
  /// Schedule automatic reconnection
  void _scheduleReconnect() {
    if (!_shouldReconnect) return;
    if (_reconnectAttempts >= _maxReconnectAttempts) {
      print("Max reconnection attempts reached. Stopping reconnection.");
      return;
    }
    
    _reconnectTimer?.cancel();
    _reconnectAttempts++;
    final calculatedDelay = _reconnectDelay.inMilliseconds * _reconnectAttempts;
    final maxDelay = const Duration(seconds: 30).inMilliseconds;
    final delayMs = calculatedDelay > maxDelay ? maxDelay : (calculatedDelay < 0 ? 0 : calculatedDelay);
    final delay = Duration(milliseconds: delayMs);
    
    print("Scheduling reconnection attempt $_reconnectAttempts in ${delay.inSeconds} seconds...");
    _reconnectTimer = Timer(delay, () {
      if (!_isConnected && _shouldReconnect) {
        print("Attempting to reconnect...");
        connect();
      }
    });
  }
  
  
  void sendAudio(Uint8List audioData) {
    if (!_isConnected || _channel == null) {
      print("Cannot send audio: not connected");
      return;
    }
    
    try {
      _channel!.sink.add(audioData);
    } catch (e) {
      print("Error sending audio: $e");
      // Connection might be dead - mark as disconnected and trigger reconnection
      _isConnected = false;
      _notifyConnectionListeners(false);
      _scheduleReconnect();
    }
  }
  
  void sendText(String text) {
    if (!_isConnected || _channel == null) {
      print("Cannot send text: not connected");
      return;
    }
    
    try {
      _channel!.sink.add(text);
    } catch (e) {
      print("Error sending text: $e");
      // Connection might be dead - mark as disconnected and trigger reconnection
      _isConnected = false;
      _notifyConnectionListeners(false);
      _scheduleReconnect();
    }
  }
  
  void _handleMessage(dynamic message) {
    if (message is String) {
      _handleTextMessage(message);
    } else if (message is Uint8List || message is List<int>) {
      final data = message is Uint8List ? message : Uint8List.fromList(message);
      onIncomingAudio?.call(data);
    }
  }
  
  void _handleTextMessage(String text) {
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      final type = json['type'] as String?;
      
      if (type == 'hello') {
        print("Server hello received");
        final sessionId = json['session_id'] as String?;
        if (sessionId != null) {
          print("Session ID: $sessionId");
        }
        // Also check for agent info in hello response
        if (json['agent'] != null && json['agent'] is Map<String, dynamic>) {
          final agent = json['agent'] as Map<String, dynamic>;
          print("Agent info in hello: id=${agent['id']}, name=${agent['name']}");
        }
      }
      
      // Forward all JSON messages (including hello) to Application service
      onIncomingJSON?.call(json);
    } catch (e) {
      print("Failed to parse JSON message: $e");
    }
  }
}

