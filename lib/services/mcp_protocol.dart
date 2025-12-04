import 'dart:io';
import 'package:battery_plus/battery_plus.dart';

class MCPMessage {
  final String type;
  final String? method;
  final Map<String, dynamic>? params;
  final String? id;
  final Map<String, dynamic>? result;
  final Map<String, dynamic>? error;
  
  MCPMessage({
    required this.type,
    this.method,
    this.params,
    this.id,
    this.result,
    this.error,
  });
}

class MCPProtocol {
  static MCPMessage? parseMessage(Map<String, dynamic> json) {
    final type = json['type'] as String?;
    if (type == null) return null;
    
    return MCPMessage(
      type: type,
      method: json['method'] as String?,
      params: json['params'] as Map<String, dynamic>?,
      id: json['id'] as String?,
      result: json['result'] as Map<String, dynamic>?,
      error: json['error'] as Map<String, dynamic>?,
    );
  }
  
  static Map<String, dynamic> createResponse(String id, Map<String, dynamic> result) {
    return {
      'jsonrpc': '2.0',
      'id': id,
      'result': result,
    };
  }
  
  static Map<String, dynamic> createErrorResponse(String id, int code, String message) {
    return {
      'jsonrpc': '2.0',
      'id': id,
      'error': {
        'code': code,
        'message': message,
      },
    };
  }
  
  static Future<Map<String, dynamic>?> handleDeviceControl(
    String method,
    Map<String, dynamic>? params,
  ) async {
    switch (method) {
      case 'device/set_volume':
        if (params != null && params['volume'] is int) {
          final volume = params['volume'] as int;
          // Note: Direct volume control may not be available on all platforms
          // This is a placeholder - actual implementation would use platform channels
          return {'success': true, 'volume': volume};
        }
        break;
        
      case 'device/set_led':
        if (params != null && params['color'] is String) {
          final color = params['color'] as String;
          // LED control - most mobile devices don't have hardware LEDs
          // This could update UI theme or notification LED if available
          return {'success': true, 'color': color};
        }
        break;
        
      case 'device/get_battery':
        try {
          final battery = Battery();
          final batteryLevel = await battery.batteryLevel;
          final batteryState = await battery.batteryState;
          return {
            'level': batteryLevel,
            'charging': batteryState == BatteryState.charging,
          };
        } catch (e) {
          print("Failed to get battery info: $e");
          return null;
        }
        
      default:
        return null;
    }
    
    return null;
  }
}

