import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'device_registration.dart';

class VoicePrintService {
  /// Get the base server URL (HTTP, not WebSocket)
  static Future<String> _getBaseServerURL() async {
    final prefs = await SharedPreferences.getInstance();
    final wsUrl = prefs.getString('serverURL') ?? 'ws://192.168.86.174:8000/xiaozhi/v1/';
    
    // Convert WebSocket URL to HTTP URL
    final uri = Uri.parse(wsUrl);
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    
    // Registration API is typically on port 8002
    final port = uri.port == 8000 ? 8002 : uri.port;
    
    return '$scheme://${uri.host}:$port';
  }

  /// Step 1: Upload audio file for voice print
  /// POST /pingping/agent/voice-print/upload-audio
  /// Content-Type: multipart/form-data
  /// Form fields: agentId, audioFile
  /// Returns: { "code": 0, "data": "audioId" }
  static Future<String?> uploadAudioFile(String agentId, File audioFile) async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/agent/voice-print/upload-audio');
      
      // Get auth token
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('authToken');
      if (authToken == null || authToken.isEmpty) {
        throw Exception('Authentication required. Please login.');
      }
      
      print("Uploading audio file for voice print: agentId=$agentId, file=${audioFile.path}");
      print("POST $url");
      
      // Create multipart request
      final request = http.MultipartRequest('POST', url);
      
      // Add headers
      final bearerToken = authToken.startsWith('Bearer ') ? authToken : 'Bearer $authToken';
      request.headers['Authorization'] = bearerToken;
      
      // Add form fields
      request.fields['agentId'] = agentId;
      
      // Add audio file
      final audioStream = http.ByteStream(audioFile.openRead());
      final audioLength = await audioFile.length();
      final multipartFile = http.MultipartFile(
        'audioFile',
        audioStream,
        audioLength,
        filename: audioFile.path.split('/').last,
      );
      request.files.add(multipartFile);
      
      // Send request
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      
      print("Upload response status: ${response.statusCode}");
      print("Upload response body: ${response.body}");
      
      if (response.statusCode == 200 || response.statusCode == 201) {
        try {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          if (json['code'] == 0 && json['data'] != null) {
            final audioId = json['data'].toString();
            print("Audio uploaded successfully. Audio ID: $audioId");
            return audioId;
          } else {
            print("Upload failed: ${json['msg'] ?? 'Unknown error'}");
            return null;
          }
        } catch (e) {
          print("Failed to parse upload response: $e");
          return null;
        }
      } else {
        print("Upload failed: ${response.statusCode} - ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error uploading audio file: $e");
      return null;
    }
  }

  /// Step 2: Create voice print record
  /// POST /pingping/agent/voice-print
  /// Content-Type: application/json
  /// Authorization: Bearer {token}
  /// Body: { "agentId": "...", "audioId": "...", "sourceName": "...", "introduce": "..." }
  static Future<bool> createVoicePrint({
    required String agentId,
    required String audioId,
    required String sourceName,
    String? introduce,
  }) async {
    try {
      final baseUrl = await _getBaseServerURL();
      final url = Uri.parse('$baseUrl/pingping/agent/voice-print');
      
      // Get auth token
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('authToken');
      if (authToken == null || authToken.isEmpty) {
        throw Exception('Authentication required. Please login.');
      }
      
      print("Creating voice print: agentId=$agentId, audioId=$audioId, sourceName=$sourceName");
      print("POST $url");
      
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': authToken.startsWith('Bearer ') ? authToken : 'Bearer $authToken',
      };
      
      final body = <String, dynamic>{
        'agentId': agentId,
        'audioId': audioId,
        'sourceName': sourceName,
      };
      
      if (introduce != null && introduce.isNotEmpty) {
        body['introduce'] = introduce;
      }
      
      final response = await http.post(
        url,
        headers: headers,
        body: jsonEncode(body),
      );
      
      print("Voice print creation response status: ${response.statusCode}");
      print("Voice print creation response body: ${response.body}");
      
      if (response.statusCode == 200 || response.statusCode == 201) {
        try {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          if (json['code'] == 0) {
            print("Voice print created successfully");
            return true;
          } else {
            print("Voice print creation failed: ${json['msg'] ?? 'Unknown error'}");
            return false;
          }
        } catch (e) {
          print("Failed to parse voice print response: $e");
          return false;
        }
      } else {
        print("Voice print creation failed: ${response.statusCode} - ${response.body}");
        return false;
      }
    } catch (e) {
      print("Error creating voice print: $e");
      return false;
    }
  }

  /// Complete flow: Record, upload, and create voice print
  static Future<bool> recordAndRegisterVoicePrint({
    required String agentId,
    required File audioFile,
    required String sourceName,
    String? introduce,
  }) async {
    try {
      // Step 1: Upload audio
      final audioId = await uploadAudioFile(agentId, audioFile);
      if (audioId == null || audioId.isEmpty) {
        return false;
      }
      
      // Step 2: Create voice print
      final success = await createVoicePrint(
        agentId: agentId,
        audioId: audioId,
        sourceName: sourceName,
        introduce: introduce,
      );
      
      return success;
    } catch (e) {
      print("Error in voice print registration flow: $e");
      return false;
    }
  }
}

