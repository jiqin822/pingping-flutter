import 'dart:io';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() async {
  final url = 'ws://192.168.86.174:8000/xiaozhi/v1/';
  
  print('Testing WebSocket connection to: $url');
  
  try {
    final uri = Uri.parse(url);
    final channel = WebSocketChannel.connect(uri);
    
    print('✅ Connected successfully!');
    
    // Listen for messages
    channel.stream.listen(
      (message) {
        print('📥 Received: $message');
      },
      onError: (error) {
        print('❌ Error: $error');
      },
      onDone: () {
        print('✅ Connection closed normally');
        exit(0);
      },
    );
    
    // Send hello message matching server expectations (from test_page.html)
    final helloMessage = {
      'type': 'hello',
      'device_id': 'test-device-123',
      'device_name': 'Web测试设备',
      'device_mac': 'AA:BB:CC:DD:EE:FF',
      'token': 'your-token1',
      'features': {'mcp': true},
    };
    
    print('📤 Sending hello message...');
    channel.sink.add(jsonEncode(helloMessage));
    
    // Keep connection open for 5 seconds
    await Future.delayed(Duration(seconds: 5));
    await channel.sink.close();
    print('✅ Test completed');
    
  } catch (e) {
    print('❌ Failed to connect: $e');
    exit(1);
  }
}

