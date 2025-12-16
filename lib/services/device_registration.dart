import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Agent model for representing available agents (AgentDTO)
class Agent {
  final String id;
  final String name;
  final String? ttsModel;
  final String? llmModel;
  final String? vllmModel;
  final String? memoryModelId;
  final String? systemPrompt;
  final int? deviceCount;
  final String? lastConnectionTime;
  
  Agent({
    required this.id,
    required this.name,
    this.ttsModel,
    this.llmModel,
    this.vllmModel,
    this.memoryModelId,
    this.systemPrompt,
    this.deviceCount,
    this.lastConnectionTime,
  });
  
  factory Agent.fromJson(Map<String, dynamic> json) {
    // Try to get agent name - check multiple possible field names
    // Priority: agentName (camelCase) > name > agent_name (snake_case)
    String? agentName = json['agentName'] as String?;
    if (agentName == null || agentName.isEmpty) {
      agentName = json['name'] as String?;
    }
    if (agentName == null || agentName.isEmpty) {
      agentName = json['agent_name'] as String?;
    }
    // Don't fall back to ID - use 'Unknown' if name is not available
    if (agentName == null || agentName.isEmpty) {
      agentName = 'Unknown Agent';
    }
    
    final agentId = json['id'] as String? ?? json['agent_id'] as String? ?? '';
    
    // Debug: Print what we're parsing
    print("Parsing Agent - ID: $agentId, agentName field: ${json['agentName']}, name field: ${json['name']}, final name: $agentName");
    
    return Agent(
      id: agentId,
      name: agentName,
      ttsModel: json['tts_model'] as String? ?? json['ttsModel'] as String?,
      llmModel: json['llm_model'] as String? ?? json['llmModel'] as String?,
      vllmModel: json['vllm_model'] as String? ?? json['vllmModel'] as String?,
      memoryModelId: json['memory_model_id'] as String? ?? json['memoryModelId'] as String?,
      systemPrompt: json['system_prompt'] as String? ?? json['systemPrompt'] as String?,
      deviceCount: json['device_count'] as int? ?? json['deviceCount'] as int?,
      lastConnectionTime: json['last_connection_time'] as String? ?? json['lastConnectionTime'] as String?,
    );
  }
}

class DeviceRegistration {
  static const String _registrationKey = 'device_registered';
  static const String _agentIdKey = 'agent_id';
  static const String _activationCodeKey = 'activation_code';

  /// Check if device is already registered
  static Future<bool> isDeviceRegistered() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_registrationKey) ?? false;
  }

  /// Get the base server URL (HTTP, not WebSocket)
  /// Registration API is typically on port 8002, while WebSocket is on port 8000
  static Future<String> _getBaseServerURL() async {
    final prefs = await SharedPreferences.getInstance();
    final wsUrl = prefs.getString('serverURL') ?? 'ws://localhost:8000/xiaozhi/v1/';
    
    // Convert WebSocket URL to HTTP URL
    // ws://host:port/path -> http://host:port
    // wss://host:port/path -> https://host:port
    final uri = Uri.parse(wsUrl);
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    
    // Registration API is typically on port 8002
    // If WebSocket is on 8000, use 8002 for HTTP API
    final port = uri.port == 8000 ? 8002 : uri.port;
    
    return '$scheme://${uri.host}:$port';
  }

  /// Get activation code from OTA endpoint (recommended method)
  /// POST /pingping/ota/
  /// Headers: Device-Id: {MAC_ADDRESS}, Client-Id: {CLIENT_ID} (optional)
  /// Response: { "activation": { "code": "123456", ... }, ... }
  static Future<String?> getActivationCodeFromOTA(String macAddress) async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/ota/');
      
      // Get client ID (use device MAC as fallback)
      final prefs = await SharedPreferences.getInstance();
      final clientId = prefs.getString('clientId') ?? macAddress;
      
      print("Getting activation code from OTA with MAC: $macAddress");
      print("POST $url");
      
      // Build request body with minimal device info
      final requestBody = {
        'version': 1,
        'mac_address': macAddress,
        'application': {
          'name': 'pingping-flutter',
          'version': '1.0.0',
        },
        'board': {
          'type': 'Flutter',
          'mac': macAddress,
        },
      };
      
      final response = await http.post(
        url,
        headers: {
          'Device-Id': macAddress,  // Required header
          'Client-Id': clientId,    // Optional header
          'Content-Type': 'application/json',
        },
        body: jsonEncode(requestBody),
      );

      print("OTA response status: ${response.statusCode}");
      print("OTA response body: ${response.body}");

      if (response.statusCode == 200 || response.statusCode == 201) {
        await prefs.setString('deviceMac', macAddress);
        
        try {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          
          // Check if device is already bound (activation field will be null)
          if (json['activation'] == null) {
            print("Device is already bound - no activation code needed");
            return null;
          }
          
          // Extract activation code from activation.code field
          if (json['activation'] is Map<String, dynamic>) {
            final activation = json['activation'] as Map<String, dynamic>;
            final activationCode = activation['code'] as String?;
            if (activationCode != null && activationCode.isNotEmpty) {
              print("Activation code received: $activationCode");
              return activationCode;
            }
          }
          
          print("OTA response format unexpected: $json");
          return null;
        } catch (e) {
          print("Failed to parse OTA response: $e");
          return null;
        }
      } else {
        print("OTA request failed: ${response.statusCode} - ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error getting activation code from OTA: $e");
      return null;
    }
  }

  /// Register device with server (backup method - generates different type of code)
  /// POST /pingping/device/register
  /// Body: { "macAddress": "AA:BB:CC:DD:EE:FF" }
  /// Response: { "code": 0, "data": "123456" }  // 6-digit code (for registration, not activation)
  /// Note: This is a backup method. Use getActivationCodeFromOTA() for the proper activation flow.
  static Future<String?> registerDevice(String macAddress) async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/device/register');
      
      print("Registering device with MAC: $macAddress (backup method)");
      print("POST $url");
      
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'macAddress': macAddress,
        }),
      );

      print("Registration response status: ${response.statusCode}");
      print("Registration response body: ${response.body}");

      if (response.statusCode == 200 || response.statusCode == 201) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('deviceMac', macAddress);
        
        try {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          // Response format: { "code": 0, "data": "123456" }
          if (json['code'] == 0 && json['data'] != null) {
            final code = json['data'].toString();
            print("Device registered. Code: $code");
            return code;
          } else {
            print("Registration response format unexpected: $json");
            return null;
          }
        } catch (e) {
          print("Failed to parse registration response: $e");
          return null;
        }
      } else {
        print("Device registration failed: ${response.statusCode} - ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error registering device: $e");
      return null;
    }
  }

  /// Unbind device from current agent
  /// POST /pingping/device/unbind
  /// Headers: Authorization: Bearer <user-token>
  /// Body: { "deviceId": "AA:BB:CC:DD:EE:FF" }
  static Future<bool> unbindDevice() async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/device/unbind');
      
      // Get device MAC address
      final prefs = await SharedPreferences.getInstance();
      final deviceMac = prefs.getString('deviceMac') ?? 'UNKOWN-DEVICE-MAC';
      
      // Get auth token
      final authToken = prefs.getString('authToken');
      if (authToken == null || authToken.isEmpty) {
        print("Auth token is required to unbind device");
        throw Exception('Authentication required. Please login.');
      }
      
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': authToken.startsWith('Bearer ') ? authToken : 'Bearer $authToken',
      };
      
      print("Unbinding device: deviceId=$deviceMac");
      print("POST $url");
      
      final response = await http.post(
        url,
        headers: headers,
        body: jsonEncode({
          'deviceId': deviceMac,
        }),
      );
      
      print("Unbind response status: ${response.statusCode}");
      print("Unbind response body: ${response.body}");
      
      if (response.statusCode == 200 || response.statusCode == 201) {
        print("Device unbound successfully");
        return true;
      } else {
        print("Device unbinding failed: ${response.statusCode} - ${response.body}");
        return false;
      }
    } catch (e) {
      print("Error unbinding device: $e");
      return false;
    }
  }

  /// Bind device to agent
  /// POST /pingping/device/bind/{agentId}/{activationCode}
  /// Headers: Authorization: Bearer <user-token>
  static Future<bool> bindDeviceToAgent(
    String agentId,
    String activationCode,
  ) async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/device/bind/$agentId/$activationCode');
      
      print("Binding device to agent: agentId=$agentId, activationCode=$activationCode");
      print("POST $url");
      
      // Get auth token for Authorization header
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('authToken');
      
      final headers = <String, String>{
        'Content-Type': 'application/json',
      };
      
      // Add Authorization header if token is available
      if (authToken != null && authToken.isNotEmpty) {
        final bearerToken = authToken.startsWith('Bearer ') 
            ? authToken 
            : 'Bearer $authToken';
        headers['Authorization'] = bearerToken;
      }
      
      final response = await http.post(
        url,
        headers: headers,
      );

      print("Binding response status: ${response.statusCode}");
      print("Binding response body: ${response.body}");

      if (response.statusCode == 200 || response.statusCode == 201) {
        await prefs.setString(_agentIdKey, agentId);
        await prefs.setString(_activationCodeKey, activationCode);
        await prefs.setBool(_registrationKey, true);
        return true;
      } else {
        print("Device binding failed: ${response.statusCode} - ${response.body}");
        return false;
      }
    } catch (e) {
      print("Error binding device: $e");
      return false;
    }
  }

  /// Get saved agent ID
  static Future<String?> getAgentId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_agentIdKey);
  }

  /// Get saved activation code
  static Future<String?> getActivationCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_activationCodeKey);
  }

  /// Fetch all available agents from server
  /// GET /pingping/agent/list
  /// Headers: Authorization: Bearer <user-token> (required - user must be logged in)
  /// Response: List of AgentDTO objects
  static Future<List<Agent>> fetchAvailableAgents() async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/agent/list');
      
      // Get auth token for Authorization header (required)
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('authToken');
      
      if (authToken == null || authToken.isEmpty) {
        print("Auth token is required to fetch agents");
        throw Exception('Authentication required. Please set Auth Token in Settings.');
      }
      
      final headers = <String, String>{
        'Content-Type': 'application/json',
      };
      
      // Add Authorization header (required)
      final bearerToken = authToken.startsWith('Bearer ') 
          ? authToken 
          : 'Bearer $authToken';
      headers['Authorization'] = bearerToken;
      
      print("Fetching agents from: GET $url");
      
      final response = await http.get(
        url,
        headers: headers,
      );
      
      print("Agents response status: ${response.statusCode}");
      print("Agents response body: ${response.body}");
      
      if (response.statusCode == 200) {
        try {
          final decoded = jsonDecode(response.body);
          
          // Handle different response formats
          List<Agent> agents = [];
          
          if (decoded is List) {
            // Format: [...]
            agents = decoded.map((item) => Agent.fromJson(item as Map<String, dynamic>)).toList();
          } else if (decoded is Map<String, dynamic>) {
            final json = decoded;
            if (json['code'] == 0 && json['data'] != null) {
              // Format: { "code": 0, "data": [...] }
              final data = json['data'];
              if (data is List) {
                agents = data.map((item) => Agent.fromJson(item as Map<String, dynamic>)).toList();
              }
            } else if (json['data'] != null && json['data'] is List) {
              // Format: { "data": [...] }
              final data = json['data'] as List;
              agents = data.map((item) => Agent.fromJson(item as Map<String, dynamic>)).toList();
            }
          }
          
          print("Fetched ${agents.length} agents");
          return agents;
        } catch (e) {
          print("Failed to parse agents response: $e");
          throw Exception('Failed to parse agents response: $e');
        }
      } else if (response.statusCode == 401) {
        throw Exception('Authentication failed. Please check your Auth Token.');
      } else {
        print("Failed to fetch agents: ${response.statusCode} - ${response.body}");
        throw Exception('Failed to fetch agents: ${response.statusCode}');
      }
    } catch (e) {
      print("Error fetching agents: $e");
      rethrow;
    }
  }

  /// Mark device as registered (for testing or manual registration)
  static Future<void> markAsRegistered() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_registrationKey, true);
  }
}

