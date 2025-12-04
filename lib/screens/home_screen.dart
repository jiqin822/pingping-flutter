import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../services/application.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  final TextEditingController _textInputController = TextEditingController();
  bool _showTextInput = false;
  bool _isSendingMessage = false; // Prevent duplicate sends
  bool _showListen1 = true; // Track which listen image to show
  
  /// Creates a notebook-style background with ruled lines
  Widget _buildNotebookBackground({required Widget child}) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white, // White paper color
      ),
      child: CustomPaint(
        painter: NotebookPainter(),
        child: child,
      ),
    );
  }
  
  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000), // Slower duration for alternating images (1 second)
    )..repeat();
    
    // Listen to animation to alternate images
    _animationController.addListener(() {
      if (_animationController.value >= 0.5 && _showListen1) {
        setState(() {
          _showListen1 = false;
        });
      } else if (_animationController.value < 0.5 && !_showListen1) {
        setState(() {
          _showListen1 = true;
        });
      }
    });
    
    final app = Provider.of<Application>(context, listen: false);
    // Start connection (async, but we don't need to wait in initState)
    app.start().catchError((e) {
      print("Error starting app: $e");
    });
  }
  
  @override
  void dispose() {
    _animationController.dispose();
    _textInputController.dispose();
    super.dispose();
  }
  
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _buildNotebookBackground(
        child: SafeArea(
          child: Column(
            children: [
              // App bar
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Agent info on the left (from Application service, updated from hello response)
                    Consumer<Application>(
                      builder: (context, app, child) {
                        final agentName = app.currentAgentName;
                        final agentId = app.currentAgentId;
                        
                        // Debug: Print agent info in UI
                        if (agentName != null || agentId != null) {
                          print("UI: Displaying agent - name: $agentName, id: $agentId");
                        }
                        
                        if (agentName != null && agentName.isNotEmpty) {
                          return Expanded(
                            child: Row(
                              children: [
                                const Icon(Icons.smart_toy, color: Color(0xFF333333), size: 18),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    agentName,
                                    style: const TextStyle(
                                      color: Color(0xFF333333),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          );
                        } else if (agentId != null && agentId.isNotEmpty) {
                          // Fallback to showing agent ID if name is not available
                          return Expanded(
                            child: Row(
                              children: [
                                const Icon(Icons.smart_toy, color: Color(0xFF333333), size: 18),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Agent: $agentId',
                                    style: const TextStyle(
                                      color: Color(0xFF333333),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          );
                        } else {
                          return const SizedBox.shrink();
                        }
                      },
                    ),
                    // Action buttons on the right
                    Consumer<Application>(
                      builder: (context, app, child) {
                        return Row(
                          children: [
                            if (app.conversationHistory.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Color(0xFF333333)),
                                onPressed: () {
                                  app.clearConversation();
                                },
                                tooltip: 'Clear conversation',
                              ),
                            IconButton(
                              icon: const Icon(Icons.settings, color: Color(0xFF333333)),
                              onPressed: () {
                                Navigator.pushNamed(context, '/settings');
                              },
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              
              // Main content
              Expanded(
                child: Consumer<Application>(
                  builder: (context, app, child) {
                    return Column(
                      children: [
                        // Conversation history or emoji display
                        Expanded(
                          child: Stack(
                            children: [
                              // Conversation list or empty state
                              app.conversationHistory.isEmpty
                                  ? Center(
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          // Otter/listen/think images display
                                          AnimatedBuilder(
                                            animation: _animationController,
                                            builder: (context, child) {
                                              // Determine which image to show based on state
                                              String imagePath;
                                              
                                              if (app.isListening) {
                                                // Show alternating listen images when recording
                                                imagePath = _showListen1 ? 'assets/listen1.png' : 'assets/listen2.png';
                                              } else if (app.deviceState == DeviceState.thinking) {
                                                // Show alternating think images when device state is thinking
                                                imagePath = _showListen1 ? 'assets/think1.png' : 'assets/think2.png';
                                              } else {
                                                // Show otter image otherwise
                                                imagePath = 'assets/otter2.png';
                                              }
                                              
                                              return Image.asset(
                                                imagePath,
                                                width: 200,
                                                height: 200,
                                                fit: BoxFit.contain,
                                              );
                                            },
                                          ),
                                      const SizedBox(height: 30),
                                      // Status text
                                      Text(
                                        app.statusMessage,
                                        style: const TextStyle(
                                          color: const Color(0xFF333333),
                                          fontSize: 20,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      // Show permission buttons if permission is denied
                                      if (app.statusMessage.contains("Microphone permission denied"))
                                        Padding(
                                          padding: const EdgeInsets.only(top: 20),
                                          child: Column(
                                            children: [
                                              ElevatedButton.icon(
                                                onPressed: () async {
                                                  // Request permission - this will trigger iOS dialog
                                                  // and make the app appear in Settings
                                                  final granted = await app.requestMicrophonePermission();
                                                  if (granted) {
                                                    // Permission granted, try starting listening
                                                    await app.startListening();
                                                  } else {
                                                    // Show message that user needs to enable in Settings
                                                    if (context.mounted) {
                                                      ScaffoldMessenger.of(context).showSnackBar(
                                                        const SnackBar(
                                                          content: Text('Permission denied. The app should now appear in Settings > Privacy & Security > Microphone. Please enable it there.'),
                                                          duration: Duration(seconds: 5),
                                                        ),
                                                      );
                                                    }
                                                  }
                                                },
                                                icon: const Icon(Icons.mic),
                                                label: const Text('Request Permission'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: Colors.green,
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 24,
                                                    vertical: 12,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 12),
                                              ElevatedButton.icon(
                                                onPressed: () async {
                                                  await openAppSettings();
                                                },
                                                icon: const Icon(Icons.settings),
                                                label: const Text('Open Settings'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: Colors.blue,
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 24,
                                                    vertical: 12,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      const SizedBox(height: 20),
                                      // Connection status
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 12,
                                            height: 12,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: app.isConnected ? Colors.green : Colors.red,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            app.isConnected ? "Connected" : "Disconnected",
                                            style: TextStyle(
                                              color: const Color(0xFF666666).withOpacity(0.9),
                                              fontSize: 14,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.builder(
                                  reverse: true,
                                  padding: const EdgeInsets.all(16.0),
                                  itemCount: app.conversationHistory.length,
                                  itemBuilder: (context, index) {
                                    final message = app.conversationHistory[app.conversationHistory.length - 1 - index];
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 12.0),
                                      child: Row(
                                        mainAxisAlignment: message.isUser
                                            ? MainAxisAlignment.end
                                            : MainAxisAlignment.start,
                                        children: [
                                          if (!message.isUser) ...[
                                            Container(
                                              width: 48,
                                              height: 48,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.black,
                                                  width: 2.0,
                                                ),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: Colors.black.withOpacity(0.2),
                                                    blurRadius: 2,
                                                    offset: const Offset(4, 4),
                                                  ),
                                                ],
                                              ),
                                              child: ClipOval(
                                                child: Image.asset(
                                                  'assets/otter3.png',
                                                  width: 48,
                                                  height: 48,
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                          ],
                                          Flexible(
                                            child: _SpeechBubble(
                                              isUser: message.isUser,
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (message.imagePath != null)
                                                    ClipRRect(
                                                      borderRadius: BorderRadius.circular(12),
                                                      child: Image.file(
                                                        File(message.imagePath!),
                                                        width: 200,
                                                        height: 200,
                                                        fit: BoxFit.cover,
                                                      ),
                                                    ),
                                                  if (message.imagePath != null && message.text.isNotEmpty)
                                                    const SizedBox(height: 8),
                                                  if (message.text.isNotEmpty)
                                                    SelectableText(
                                                      message.text,
                                                      style: TextStyle(
                                                        color: message.isUser ? const Color(0xFF333333) : const Color(0xFF333333),
                                                        fontSize: 16,
                                                        height: 1.5,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          if (message.isUser) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              width: 48,
                                              height: 48,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: Colors.green,
                                                border: Border.all(
                                                  color: Colors.black,
                                                  width: 2.0,
                                                ),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: Colors.black.withOpacity(0.2),
                                                    blurRadius: 2,
                                                    offset: const Offset(4, 4),
                                                  ),
                                                ],
                                              ),
                                              child: const Icon(
                                                Icons.person,
                                                color: Color(0xFF333333),
                                                size: 28,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              // Overlay thinking images when waiting for response
                              if (app.conversationHistory.isNotEmpty &&
                                  app.deviceState == DeviceState.thinking)
                                Center(
                                  child: AnimatedBuilder(
                                    animation: _animationController,
                                    builder: (context, child) {
                                      return Image.asset(
                                        _showListen1 ? 'assets/think1.png' : 'assets/think2.png',
                                        width: 200,
                                        height: 200,
                                        fit: BoxFit.contain,
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        
                        // Text input section (toggleable)
                        if (_showTextInput)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0),
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFFFF).withOpacity(0.7),
                                borderRadius: BorderRadius.circular(25),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.1),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.camera_alt, color: Color(0xFF333333)),
                                    onPressed: () async {
                                      // Show dialog to choose camera or gallery
                                      if (context.mounted) {
                                        final source = await showDialog<bool>(
                                          context: context,
                                          builder: (context) => AlertDialog(
                                            title: const Text('Select Image Source'),
                                            content: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                ListTile(
                                                  leading: const Icon(Icons.camera_alt),
                                                  title: const Text('Camera'),
                                                  onTap: () => Navigator.pop(context, true),
                                                ),
                                                ListTile(
                                                  leading: const Icon(Icons.photo_library),
                                                  title: const Text('Photo Library'),
                                                  onTap: () => Navigator.pop(context, false),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                        
                                        if (source != null) {
                                          await app.pickAndSendImage(fromCamera: source);
                                        }
                                      }
                                    },
                                    tooltip: 'Add image',
                                  ),
                                  Expanded(
                                    child: TextField(
                                      controller: _textInputController,
                                      style: const TextStyle(color: Color(0xFF333333)),
                                      decoration: const InputDecoration(
                                        hintText: 'Type your message...',
                                        hintStyle: TextStyle(color: Color(0xFF999999)),
                                        border: InputBorder.none,
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 20,
                                          vertical: 12,
                                        ),
                                      ),
                                      onSubmitted: (text) async {
                                        if (text.trim().isNotEmpty && !_isSendingMessage) {
                                          _isSendingMessage = true;
                                          try {
                                            await app.sendTextMessage(text);
                                            _textInputController.clear();
                                          } finally {
                                            _isSendingMessage = false;
                                          }
                                        }
                                      },
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.send, color: Color(0xFF333333)),
                                    onPressed: () async {
                                      final text = _textInputController.text;
                                      if (text.trim().isNotEmpty && !_isSendingMessage) {
                                        _isSendingMessage = true;
                                        try {
                                          await app.sendTextMessage(text);
                                          _textInputController.clear();
                                        } finally {
                                          _isSendingMessage = false;
                                        }
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        
                        // Toggle button for text/voice input
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                icon: Icon(
                                  _showTextInput ? Icons.mic : Icons.keyboard,
                                  color: const Color(0xFF666666),
                                ),
                                onPressed: () async {
                                  // If switching to text mode and currently listening, stop recording
                                  if (_showTextInput && app.isListening) {
                                    await app.stopListening();
                                  }
                                  setState(() {
                                    _showTextInput = !_showTextInput;
                                    if (!_showTextInput) {
                                      _textInputController.clear();
                                    }
                                  });
                                },
                                tooltip: _showTextInput ? 'Switch to voice' : 'Switch to text',
                              ),
                            ],
                          ),
                        ),
                        
                        // Main action button (voice) - only show when not in text input mode
                        if (!_showTextInput)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 50),
                            child: Consumer<Application>(
                              builder: (context, app, _) {
                                final audioLevel = app.audioLevel;
                                final isListening = app.isListening;
                                final isSendingAudio = app.isSendingAudio;
                                
                                return GestureDetector(
                                  onTap: () async {
                                    if (app.isListening) {
                                      await app.stopListening();
                                    } else {
                                      await app.startListening();
                                      
                                      // If permission was denied, show dialog
                                      if (app.statusMessage.contains("Microphone permission denied")) {
                                        if (context.mounted) {
                                          _showPermissionDialog(context);
                                        }
                                      }
                                    }
                                  },
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      // Audio level indicator (pulsing circle)
                                      if (isListening && audioLevel > 0.1)
                                        AnimatedContainer(
                                          duration: const Duration(milliseconds: 100),
                                          width: 80 + (audioLevel * 30),
                                          height: 80 + (audioLevel * 30),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.red.withOpacity(0.3 * audioLevel),
                                          ),
                                        ),
                                      // Main button
                                      Container(
                                        width: 80,
                                        height: 80,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isListening 
                                              ? (audioLevel > 0.1 ? Colors.red : Colors.orange)
                                              : Colors.blue,
                                          border: Border.all(
                                            color: Colors.black,
                                            width: 2.0,
                                          ),
                                          boxShadow: [
                                            // Base drop shadow
                                            BoxShadow(
                                              color: Colors.black.withOpacity(0.2),
                                              blurRadius: 2,
                                              offset: const Offset(4, 4),
                                            ),
                                            // Additional pulsing shadow when listening with audio
                                            if (isListening && audioLevel > 0.1)
                                              BoxShadow(
                                                color: Colors.red.withOpacity(0.5 * audioLevel),
                                                blurRadius: 20 * audioLevel,
                                                spreadRadius: 5 * audioLevel,
                                              ),
                                          ],
                                        ),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            // Icon
                                            Icon(
                                              isListening ? Icons.mic : Icons.mic_none,
                                              color: Colors.white, // White for contrast on colored button
                                              size: 30,
                                            ),
                                            // Processing/sending indicator (spinner)
                                            if (isSendingAudio)
                                              Positioned(
                                                bottom: 5,
                                                child: Container(
                                                  width: 20,
                                                  height: 20,
                                                  child: CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      // Sending indicator text (optional, below button)
                                      if (isSendingAudio && isListening)
                                        Positioned(
                                          bottom: -25,
                                          child: Text(
                                            'Sending...',
                                            style: TextStyle(
                                              color: Colors.white.withOpacity(0.8),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  
  void _showPermissionDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Microphone Permission Required'),
          content: const Text(
            'The Otter School needs microphone access to record your voice.\n\n'
            'Please enable microphone permission in Settings:\n'
            'Settings > Privacy & Security > Microphone > The Otter School',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await openAppSettings();
              },
              child: const Text('Open Settings'),
            ),
          ],
        );
      },
    );
  }
}

/// Custom speech bubble widget with tail
class _SpeechBubble extends StatelessWidget {
  final bool isUser;
  final Widget child;
  
  const _SpeechBubble({
    required this.isUser,
    required this.child,
  });
  
  @override
  Widget build(BuildContext context) {
    const borderRadius = 18.0;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 2,
            offset: const Offset(4, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: CustomPaint(
          painter: _SpeechBubblePainter(
            backgroundColor: isUser ? Colors.white : const Color(0xFF90EE90), // Lower saturation green for AI, white for user
            borderColor: Colors.black,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Custom painter for speech bubble with tail
class _SpeechBubblePainter extends CustomPainter {
  final Color backgroundColor;
  final Color borderColor;
  
  _SpeechBubblePainter({
    required this.backgroundColor,
    required this.borderColor,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    
    // Rounded rectangle for main bubble (no tail)
    final borderRadius = 18.0;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Radius.circular(borderRadius),
    );
    
    // Draw main bubble only
    canvas.drawRRect(rect, paint);
    canvas.drawRRect(rect, borderPaint);
  }
  
  @override
  bool shouldRepaint(_SpeechBubblePainter oldDelegate) {
    return oldDelegate.backgroundColor != backgroundColor ||
           oldDelegate.borderColor != borderColor;
  }
}

/// Custom painter for notebook ruled lines
class NotebookPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFE0E0E0) // Light gray for lines
      ..strokeWidth = 1.0;
    
    // Draw vertical margin line on the left (like a notebook margin)
    final marginX = 40.0;
    canvas.drawLine(
      Offset(marginX, 0),
      Offset(marginX, size.height),
      paint..color = const Color(0xFFFF6B6B), // Red margin line
    );
    
    // Draw horizontal ruled lines (like notebook paper)
    final lineSpacing = 32.0; // Spacing between lines (increased from 24.0)
    double y = 100.0; // Start below the app bar area
    
    while (y < size.height) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        paint..color = const Color(0xFFE0E0E0),
      );
      y += lineSpacing;
    }
  }
  
  @override
  bool shouldRepaint(NotebookPainter oldDelegate) => false;
}

