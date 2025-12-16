import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'audio_service.dart';
import 'websocket_protocol.dart';
import 'device_registration.dart';

enum DeviceState {
  unknown,
  idle,
  listening,
  thinking,
  speaking,
  error,
}

class ConversationMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final String? imagePath; // Path to local image file
  final String? imageBase64; // Base64 encoded image for sending
  
  ConversationMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.imagePath,
    this.imageBase64,
  });
}

class Application extends ChangeNotifier {
  static final Application _instance = Application._();
  static Application get instance => _instance;
  
  Application._() {
    _setupBindings();
  }
  
  DeviceState _deviceState = DeviceState.unknown;
  bool _isConnected = false;
  bool _isListening = false;
  bool _isRemoteSpeaking = false;
  String? _currentSessionId;
  String? _currentAgentId;
  String? _currentAgentName;
  String _statusMessage = "Initializing...";
  final List<ConversationMessage> _conversationHistory = [];
  double _audioLevel = 0.0; // Audio level (0.0 to 1.0) for visual indicator
  bool _isSendingAudio = false; // Track when audio is being processed and sent
  String? _lastSentTextMessage; // Track last sent text to avoid duplicates from STT
  int? _currentStreamingMessageIndex; // Index of the message currently being streamed
  
  final AudioService _audioService = AudioService();
  final WebSocketProtocol _protocolService = WebSocketProtocol();
  
  DeviceState get deviceState => _deviceState;
  bool get isConnected => _isConnected;
  bool get isListening => _isListening;
  String get statusMessage => _statusMessage;
  WebSocketProtocol get protocolService => _protocolService;
  AudioService get audioService => _audioService;
  List<ConversationMessage> get conversationHistory => List.unmodifiable(_conversationHistory);
  double get audioLevel => _audioLevel; // Audio level for visual indicator
  bool get isSendingAudio => _isSendingAudio; // Whether audio is being processed and sent
  String? get currentAgentId => _currentAgentId;
  String? get currentAgentName => _currentAgentName;
  
  /// Request microphone permission proactively
  Future<bool> requestMicrophonePermission() async {
    return await _audioService.requestPermissionProactively();
  }
  
  /// Request camera permission
  Future<bool> requestCameraPermission() async {
    final status = await Permission.camera.request();
    return status.isGranted;
  }
  
  /// Request photo library permission
  Future<bool> requestPhotoLibraryPermission() async {
    final status = await Permission.photos.request();
    return status.isGranted;
  }
  
  Future<void> start() async {
    _statusMessage = "Connecting to server...";
    notifyListeners();
    
    // Check if device is registered before connecting
    final isRegistered = await DeviceRegistration.isDeviceRegistered();
    if (!isRegistered) {
      _statusMessage = "Device not registered. Please register in Settings.";
      notifyListeners();
      return;
    }
    
    _protocolService.connect();
    
    // Set up connection listener to track connection state
    _protocolService.addConnectionListener((connected) {
      _isConnected = connected;
      if (connected) {
        _statusMessage = "Connected";
        _deviceState = DeviceState.idle;
      } else {
        _statusMessage = "Disconnected. Reconnecting...";
        _deviceState = DeviceState.error;
      }
      notifyListeners();
    });
    
    // Don't request permission on startup - let user trigger it when they tap the mic button
    // This avoids potential startup issues
  }
  
  Future<void> startListening() async {
    // Ensure connection is established before starting to listen
    await _protocolService.ensureConnected();
    
    if (!_isConnected) {
      _statusMessage = "Not connected to server";
      notifyListeners();
      return;
    }
    
    // Send listen start message to server (matching test_page.html protocol)
    final startMessage = {
      'type': 'listen',
      'mode': 'manual',
      'state': 'start',
    };
    _protocolService.sendText(jsonEncode(startMessage));
    
    // Reset streaming index when starting new interaction
    _currentStreamingMessageIndex = null;
    
    // Set up audio level callback for visual indicator
    _audioService.onAudioLevel = (level) {
      _audioLevel = level;
      notifyListeners();
    };
    
    // Set up audio sending callback for processing indicator
    _audioService.onSendingAudio = (isSending) {
      _isSendingAudio = isSending;
      notifyListeners();
    };
    
    // Request microphone permission before starting
    final success = await _audioService.startRecording((audioData) {
      _protocolService.sendAudio(audioData);
    });
    
    if (!success) {
      _deviceState = DeviceState.error;
      _isListening = false;
      _statusMessage = "Microphone permission denied. Please enable in Settings.";
      notifyListeners();
      return;
    }
    
    _deviceState = DeviceState.listening;
    _isListening = true;
    _statusMessage = "Listening...";
    notifyListeners();
  }
  
  Future<void> stopListening() async {
    _isListening = false;
    _audioLevel = 0.0; // Reset audio level
    notifyListeners();
    
    // Clear audio level callback
    _audioService.onAudioLevel = null;
    _audioService.onSendingAudio = null;
    _isSendingAudio = false;
    
    // Send empty Opus frame to signal end of audio stream (matching test_page.html protocol)
    if (_isConnected && _protocolService != null) {
      final emptyFrame = Uint8List(0);
      _protocolService.sendAudio(emptyFrame);
      
      // Send listen stop message
      final stopMessage = {
        'type': 'listen',
        'mode': 'manual',
        'state': 'stop',
      };
      _protocolService.sendText(jsonEncode(stopMessage));
    }
    
    await _audioService.stopRecording();
    _deviceState = DeviceState.idle;
    _statusMessage = "Ready";
    notifyListeners();
  }
  
  /// Send a text message to the server
  Future<void> sendTextMessage(String text) async {
    if (!_isConnected) {
      _statusMessage = "Not connected to server";
      notifyListeners();
      return;
    }
    
    if (text.trim().isEmpty) {
      return;
    }
    
    final messageText = text.trim();
    
    // Store the sent message to avoid duplicates from STT echo
    _lastSentTextMessage = messageText;
    
    // Clear streaming index when user message is added (different speaker enters)
    _currentStreamingMessageIndex = null;
    
    // Add user message to conversation history
    _conversationHistory.add(ConversationMessage(
      text: messageText,
      isUser: true,
      timestamp: DateTime.now(),
    ));
    notifyListeners();
    
    // Clear the stored message after a delay to allow for STT echo detection
    Future.delayed(const Duration(seconds: 3), () {
      if (_lastSentTextMessage == messageText) {
        _lastSentTextMessage = null;
      }
    });
    
    // If server is speaking, send abort message first (from test_page.html)
    if (_isRemoteSpeaking && _currentSessionId != null) {
      final abortMessage = {
        'session_id': _currentSessionId,
        'type': 'abort',
        'reason': 'wake_word_detected',
      };
      _protocolService.sendText(jsonEncode(abortMessage));
    }
    
    // Format message according to server expectations (from test_page.html)
    final message = {
      'type': 'listen',
      'mode': 'manual',
      'state': 'detect',
      'text': messageText,
    };
    
    _deviceState = DeviceState.thinking;
    _statusMessage = "Sending message...";
    notifyListeners();
    
    _protocolService.sendText(jsonEncode(message));
  }
  
  /// Pick an image from camera or gallery and send it with text for VLM chat
  Future<void> pickAndSendImage({bool fromCamera = true}) async {
    if (!_isConnected) {
      _statusMessage = "Not connected to server";
      notifyListeners();
      return;
    }
    
    try {
      // Request permission
      bool hasPermission = false;
      if (fromCamera) {
        hasPermission = await requestCameraPermission();
      } else {
        hasPermission = await requestPhotoLibraryPermission();
      }
      
      if (!hasPermission) {
        _statusMessage = fromCamera 
            ? "Camera permission denied. Please enable in Settings."
            : "Photo library permission denied. Please enable in Settings.";
        notifyListeners();
        return;
      }
      
      // Pick image
      final ImagePicker picker = ImagePicker();
      final XFile? image = fromCamera
          ? await picker.pickImage(source: ImageSource.camera)
          : await picker.pickImage(source: ImageSource.gallery);
      
      if (image == null) {
        return; // User cancelled
      }
      
      // Read image file and convert to base64
      final imageBytes = await image.readAsBytes();
      final imageBase64 = base64Encode(imageBytes);
      
      // Clear streaming index when user message is added (different speaker enters)
      _currentStreamingMessageIndex = null;
      
      // Add placeholder message to conversation (will be updated with text if provided)
      final messageIndex = _conversationHistory.length;
      _conversationHistory.add(ConversationMessage(
        text: "[Image]",
        isUser: true,
        timestamp: DateTime.now(),
        imagePath: image.path,
        imageBase64: imageBase64,
      ));
      notifyListeners();
      
      // If server is speaking, send abort message first
      if (_isRemoteSpeaking && _currentSessionId != null) {
        final abortMessage = {
          'session_id': _currentSessionId,
          'type': 'abort',
          'reason': 'wake_word_detected',
        };
        _protocolService.sendText(jsonEncode(abortMessage));
      }
      
      // Format message with image for VLM chat
      // Assuming the server expects base64 image in the message
      final message = {
        'type': 'listen',
        'mode': 'manual',
        'state': 'detect',
        'text': '', // Can be empty or include text prompt
        'image': imageBase64, // Base64 encoded image
        'image_format': 'jpeg', // or 'png' based on image type
      };
      
      _deviceState = DeviceState.thinking;
      _statusMessage = "Sending image...";
      notifyListeners();
      
      _protocolService.sendText(jsonEncode(message));
    } catch (e) {
      print("Error picking/sending image: $e");
      _statusMessage = "Error: Failed to send image";
      notifyListeners();
    }
  }
  
  /// Send text message with an image for VLM chat
  Future<void> sendImageWithText(String text, String imageBase64, {String imageFormat = 'jpeg'}) async {
    if (!_isConnected) {
      _statusMessage = "Not connected to server";
      notifyListeners();
      return;
    }
    
    if (text.trim().isEmpty && imageBase64.isEmpty) {
      return;
    }
    
    final messageText = text.trim();
    
    // Clear streaming index when user message is added (different speaker enters)
    _currentStreamingMessageIndex = null;
    
    // Add user message to conversation history
    _conversationHistory.add(ConversationMessage(
      text: messageText.isEmpty ? "[Image]" : messageText,
      isUser: true,
      timestamp: DateTime.now(),
      imageBase64: imageBase64,
    ));
    notifyListeners();
    
    // If server is speaking, send abort message first
    if (_isRemoteSpeaking && _currentSessionId != null) {
      final abortMessage = {
        'session_id': _currentSessionId,
        'type': 'abort',
        'reason': 'wake_word_detected',
      };
      _protocolService.sendText(jsonEncode(abortMessage));
    }
    
    // Format message with image for VLM chat
    final message = {
      'type': 'listen',
      'mode': 'manual',
      'state': 'detect',
      'text': messageText,
      'image': imageBase64,
      'image_format': imageFormat,
    };
    
    _deviceState = DeviceState.thinking;
    _statusMessage = "Sending message with image...";
    notifyListeners();
    
    _protocolService.sendText(jsonEncode(message));
  }
  
  void _setupBindings() {
    // Monitor connection status
    _protocolService.addConnectionListener((connected) {
      _isConnected = connected;
      if (connected) {
        _deviceState = DeviceState.idle;
        _statusMessage = "Ready";
      } else {
        _deviceState = DeviceState.error;
        _statusMessage = "Disconnected";
      }
      notifyListeners();
    });
    
    // Handle incoming audio
    _protocolService.onIncomingAudio = (audioData) {
      // Check if this is user message TTS (echo/confirmation) or assistant response
      // If last message is from user, it's user message TTS - stay in thinking state
      // If last message is from assistant, it's assistant response - transition to speaking
      final isUserMessageTTS = _conversationHistory.isNotEmpty && 
                                _conversationHistory.last.isUser;
      
      if (!isUserMessageTTS) {
        // This is assistant response audio - transition to speaking
        _deviceState = DeviceState.speaking;
        _statusMessage = "Speaking...";
      }
      // If it's user message TTS, keep thinking state to show thinking images
      
      _isRemoteSpeaking = true;
      notifyListeners();
      _audioService.playAudio(audioData);
    };
    
    // Handle JSON messages
    _protocolService.onIncomingJSON = (json) {
      _handleJSONMessage(json);
    };
    
    // Monitor audio playback completion
    _audioService.onPlaybackComplete = () {
      _isRemoteSpeaking = false;
      if (!_isListening) {
        // Check if we're still waiting for assistant response
        // If last message is from user, we're still thinking (waiting for response)
        // Otherwise, go to idle
        final isWaitingForResponse = _conversationHistory.isNotEmpty && 
                                     _conversationHistory.last.isUser;
        
        if (isWaitingForResponse) {
          _deviceState = DeviceState.thinking;
          _statusMessage = "Thinking...";
        } else {
          _deviceState = DeviceState.idle;
          _statusMessage = "Ready";
        }
        notifyListeners();
      }
    };
  }
  
  void _handleJSONMessage(Map<String, dynamic> json) {
    final type = json['type'] as String?;
    if (type == null) return;
    
    switch (type) {
      case 'hello':
        _statusMessage = "Connected";
        _currentSessionId = json['session_id'] as String?;
        
        // Debug: Print entire hello message
        print("=== Hello message received ===");
        print("Full hello JSON: $json");
        
        // Extract agent information from hello response
        if (json['agent'] != null) {
          print("Agent field exists, type: ${json['agent'].runtimeType}");
          if (json['agent'] is Map<String, dynamic>) {
            final agent = json['agent'] as Map<String, dynamic>;
            _currentAgentId = agent['id'] as String?;
            _currentAgentName = agent['name'] as String?;
            print("Agent info extracted: id=${_currentAgentId}, name=${_currentAgentName}");
          } else {
            print("Agent field is not a Map, it's: ${json['agent']}");
          }
        } else {
          print("No 'agent' field in hello message");
        }
        
        print("Current agent state after hello: id=${_currentAgentId}, name=${_currentAgentName}");
        notifyListeners();
        break;
        
      case 'stt':
        // Speech-to-text result (user's spoken input)
        // Skip if this matches a recently sent text message (to avoid duplicates in text mode)
        final sttText = json['text'] as String?;
        if (sttText != null && sttText.trim().isNotEmpty) {
          // Check if this STT text matches a recently sent text message
          if (_lastSentTextMessage != null && 
              sttText.trim() == _lastSentTextMessage?.trim()) {
            // This is an echo of a text message we just sent - skip it
            print("Skipping duplicate STT message: $sttText");
            _lastSentTextMessage = null; // Clear it so it won't match again
            break;
          }
          
          // Clear streaming index when user message is added (different speaker enters)
          _currentStreamingMessageIndex = null;
          
          _conversationHistory.add(ConversationMessage(
            text: sttText,
            isUser: true,
            timestamp: DateTime.now(),
          ));
          
          // After adding user message, we're now waiting for the server's response
          _deviceState = DeviceState.thinking;
          _statusMessage = "Thinking...";
          notifyListeners();
        }
        break;
        
      case 'llm':
        // LLM text response - support streaming
        final llmText = json['text'] as String?;
        final isStream = json['stream'] as bool? ?? false;
        final isDone = json['done'] as bool? ?? false;
        final isChunk = json['chunk'] as bool? ?? false;
        final isStop = json['stop'] as bool? ?? false;
        final llmState = json['state'] as String?;
        
        // Check if this is a stop signal
        final isStopSignal = isStop || isDone || llmState == 'stop' || llmState == 'sentence_end' || llmState == 'sentence_last';
        
        if (llmText != null && llmText.isNotEmpty) {
          // Find the target message to append to
          int? targetIndex;
          
          if (_currentStreamingMessageIndex != null && 
              _currentStreamingMessageIndex! < _conversationHistory.length) {
            // Verify the streaming message is still valid (no user message came after it)
            bool isValid = true;
            for (int i = _currentStreamingMessageIndex! + 1; i < _conversationHistory.length; i++) {
              if (_conversationHistory[i].isUser) {
                isValid = false;
                break;
              }
            }
            if (isValid && !_conversationHistory[_currentStreamingMessageIndex!].isUser) {
              targetIndex = _currentStreamingMessageIndex;
            }
          }
          
          // Only check last message if we don't have a valid streaming index
          if (targetIndex == null && _conversationHistory.isNotEmpty) {
            // Only append to the last assistant message if it's the most recent message
            // (i.e., no user message came after it)
            final lastMessage = _conversationHistory[_conversationHistory.length - 1];
            if (!lastMessage.isUser) {
              // Last message is from assistant, so we can append to it
              targetIndex = _conversationHistory.length - 1;
            }
            // If last message is from user, don't append - create new message instead
          }
          
          if (targetIndex != null && targetIndex < _conversationHistory.length) {
            // Append to existing message
            final existingMessage = _conversationHistory[targetIndex];
            
            // Check if new text is cumulative (contains old text) or incremental (needs append)
            String newText;
            if (llmText.startsWith(existingMessage.text)) {
              // Server sent cumulative text (full text so far)
              newText = llmText;
            } else {
              // Server sent incremental chunk - append it
              newText = existingMessage.text + llmText;
            }
            
            _conversationHistory[targetIndex] = ConversationMessage(
              text: newText,
              isUser: false,
              timestamp: existingMessage.timestamp,
              imagePath: existingMessage.imagePath,
              imageBase64: existingMessage.imageBase64,
            );
            // Update streaming index if not set (to keep track for future appends)
            if (_currentStreamingMessageIndex == null) {
              _currentStreamingMessageIndex = targetIndex;
            }
          } else {
            // No existing assistant message - create new one
            // Keep original text with emojis and markdown
            _conversationHistory.add(ConversationMessage(
              text: llmText,
              isUser: false,
              timestamp: DateTime.now(),
            ));
            _currentStreamingMessageIndex = _conversationHistory.length - 1;
          }
          notifyListeners();
        }
        
        // Clear streaming index only when stop signal is received
        // If no stop is found, keep the index so we continue appending to the same message
        if (isStopSignal) {
          _currentStreamingMessageIndex = null;
        }
        break;
        
      case 'tts':
        // Text-to-speech (audio response) - also display text if available
        final ttsText = json['text'] as String?;
        final ttsState = json['state'] as String?;
        final isStop = json['stop'] as bool? ?? false;
        final isDone = json['done'] as bool? ?? false;
        
        // Check if this is a stop signal
        final isStopSignal = isStop || isDone || ttsState == 'stop' || ttsState == 'sentence_end' || ttsState == 'sentence_last';
        
        if (ttsText != null && ttsText.trim().isNotEmpty) {
          // Find the target message to append to
          int? targetIndex;
          
          if (_currentStreamingMessageIndex != null && 
              _currentStreamingMessageIndex! < _conversationHistory.length) {
            // Verify the streaming message is still valid (no user message came after it)
            bool isValid = true;
            for (int i = _currentStreamingMessageIndex! + 1; i < _conversationHistory.length; i++) {
              if (_conversationHistory[i].isUser) {
                isValid = false;
                break;
              }
            }
            if (isValid && !_conversationHistory[_currentStreamingMessageIndex!].isUser) {
              targetIndex = _currentStreamingMessageIndex;
            }
          }
          
          // Only check last message if we don't have a valid streaming index
          if (targetIndex == null && _conversationHistory.isNotEmpty) {
            // Only append to the last assistant message if it's the most recent message
            // (i.e., no user message came after it)
            final lastMessage = _conversationHistory[_conversationHistory.length - 1];
            if (!lastMessage.isUser) {
              // Last message is from assistant, so we can append to it
              targetIndex = _conversationHistory.length - 1;
            }
            // If last message is from user, don't append - create new message instead
          }
          
          if (targetIndex != null && targetIndex < _conversationHistory.length) {
            // Append to existing message
            final existingMessage = _conversationHistory[targetIndex];
            _conversationHistory[targetIndex] = ConversationMessage(
              text: existingMessage.text + ttsText,
              isUser: false,
              timestamp: existingMessage.timestamp,
              imagePath: existingMessage.imagePath,
              imageBase64: existingMessage.imageBase64,
            );
            // Update streaming index if not set (to keep track for future appends)
            if (_currentStreamingMessageIndex == null) {
              _currentStreamingMessageIndex = targetIndex;
            }
          } else {
            // No existing assistant message - create new one
            _conversationHistory.add(ConversationMessage(
              text: ttsText,
              isUser: false,
              timestamp: DateTime.now(),
            ));
            _currentStreamingMessageIndex = _conversationHistory.length - 1;
          }
          notifyListeners();
        }
        
        // Clear streaming index only when stop signal is received
        // If no stop is found, keep the index so we continue appending to the same message
        if (isStopSignal) {
          _currentStreamingMessageIndex = null;
        }
        break;
        
      case 'chat':
        // Chat messages might also support streaming
        final chatText = json['text'] as String?;
        final isStream = json['stream'] as bool? ?? false;
        final isDone = json['done'] as bool? ?? false;
        final isChunk = json['chunk'] as bool? ?? false;
        
        if (chatText != null && chatText.isNotEmpty) {
          final isStreaming = isStream || isChunk;
          
          if (isStreaming) {
            // This is a streaming chunk
            if (_currentStreamingMessageIndex != null && 
                _currentStreamingMessageIndex! < _conversationHistory.length) {
              // Verify the streaming message is still valid (no user message came after it)
              bool isValid = true;
              for (int i = _currentStreamingMessageIndex! + 1; i < _conversationHistory.length; i++) {
                if (_conversationHistory[i].isUser) {
                  isValid = false;
                  break;
                }
              }
              
              if (isValid && !_conversationHistory[_currentStreamingMessageIndex!].isUser) {
                // Update existing streaming message
                final existingMessage = _conversationHistory[_currentStreamingMessageIndex!];
              
              // Check if new text is cumulative or incremental
              String newText;
              if (chatText.startsWith(existingMessage.text)) {
                newText = chatText; // Cumulative
              } else {
                newText = existingMessage.text + chatText; // Incremental
              }
              
                _conversationHistory[_currentStreamingMessageIndex!] = ConversationMessage(
                  text: newText,
                  isUser: false,
                  timestamp: existingMessage.timestamp,
                  imagePath: existingMessage.imagePath,
                  imageBase64: existingMessage.imageBase64,
                );
              } else {
                // Streaming index is invalid (user message came after), start new message
                _currentStreamingMessageIndex = null;
              }
            }
            
            if (_currentStreamingMessageIndex == null) {
              // Start new streaming message
              _conversationHistory.add(ConversationMessage(
                text: chatText,
                isUser: false,
                timestamp: DateTime.now(),
              ));
              _currentStreamingMessageIndex = _conversationHistory.length - 1;
            }
            notifyListeners();
          }
        }
        
        // If stream is done, clear the streaming index
        if (isDone || (!isStream && !isChunk)) {
          _currentStreamingMessageIndex = null;
        }
        
        final state = json['state'] as String?;
        switch (state) {
          case 'listening':
            _deviceState = DeviceState.listening;
            _statusMessage = "Listening...";
            break;
          case 'thinking':
            _deviceState = DeviceState.thinking;
            _statusMessage = "Thinking...";
            break;
          case 'speaking':
            _deviceState = DeviceState.speaking;
            _statusMessage = "Speaking...";
            break;
          default:
            _deviceState = DeviceState.idle;
            _statusMessage = "Ready";
        }
        notifyListeners();
        break;
        
      case 'error':
        _deviceState = DeviceState.error;
        final message = json['message'] as String?;
        _statusMessage = message != null ? "Error: $message" : "Error occurred";
        notifyListeners();
        break;
    }
  }
  
  /// Clear conversation history
  void clearConversation() {
    _conversationHistory.clear();
    notifyListeners();
  }
}

