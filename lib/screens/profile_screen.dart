import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:path_provider/path_provider.dart';
import '../services/application.dart';
import '../services/device_registration.dart';
import '../services/voice_print_service.dart';
import '../services/auth_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final TextEditingController _sourceNameController = TextEditingController();
  final TextEditingController _introduceController = TextEditingController();
  
  bool _isRecording = false;
  bool _isUploading = false;
  String? _recordedAudioPath;
  String? _username;
  String? _currentAgentId;
  String? _currentAgentName;
  
  @override
  void initState() {
    super.initState();
    _loadUserInfo();
    _loadCurrentAgent();
  }
  
  @override
  void dispose() {
    _sourceNameController.dispose();
    _introduceController.dispose();
    super.dispose();
  }
  
  Future<void> _loadUserInfo() async {
    final username = await AuthService.getUsername();
    setState(() {
      _username = username;
    });
  }
  
  Future<void> _loadCurrentAgent() async {
    final agentId = await DeviceRegistration.getAgentId();
    if (agentId != null && agentId.isNotEmpty) {
      try {
        final agents = await DeviceRegistration.fetchAvailableAgents();
        final agent = agents.firstWhere(
          (a) => a.id == agentId,
          orElse: () => Agent(id: agentId, name: agentId),
        );
        setState(() {
          _currentAgentId = agent.id;
          _currentAgentName = agent.name;
        });
      } catch (e) {
        setState(() {
          _currentAgentId = agentId;
          _currentAgentName = agentId;
        });
      }
    }
  }
  
  Future<void> _startRecording() async {
    final app = Provider.of<Application>(context, listen: false);
    
    // Request microphone permission
    final hasPermission = await app.requestMicrophonePermission();
    if (!hasPermission) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Microphone permission is required to record voice.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    
    try {
      // Get temporary directory for recording
      final tempDir = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      // Use .pcm extension for better compatibility with FlutterSound
      final filePath = '${tempDir.path}/voice_print_$timestamp.pcm';
      
      setState(() {
        _isRecording = true;
        _recordedAudioPath = null;
      });
      
      // Record to file using audio service
      // Note: recordToFile will record for the specified duration automatically
      final recordedPath = await app.audioService.recordToFile(
        filePath,
        durationSeconds: 10, // Record for 10 seconds
      );
      
      // Note: The recording happens asynchronously in recordToFile
      // The UI will show "Recording..." state while it's recording
      
      setState(() {
        _isRecording = false;
        _recordedAudioPath = recordedPath;
      });
      
      if (recordedPath != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Recording completed!'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        throw Exception('Failed to record audio');
      }
    } catch (e) {
      print("Recording error: $e");
      setState(() {
        _isRecording = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Recording failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  
  Future<void> _uploadAndRegisterVoicePrint() async {
    if (_recordedAudioPath == null || !File(_recordedAudioPath!).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please record an audio file first.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    
    if (_sourceNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your name.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    
    if (_currentAgentId == null || _currentAgentId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No agent selected. Please bind device to an agent first.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    
    setState(() {
      _isUploading = true;
    });
    
    try {
      final audioFile = File(_recordedAudioPath!);
      
      // Upload and register voice print
      final success = await VoicePrintService.recordAndRegisterVoicePrint(
        agentId: _currentAgentId!,
        audioFile: audioFile,
        sourceName: _sourceNameController.text.trim(),
        introduce: _introduceController.text.trim().isEmpty 
            ? null 
            : _introduceController.text.trim(),
      );
      
      setState(() {
        _isUploading = false;
      });
      
      if (success) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Voice print registered successfully!'),
              backgroundColor: Colors.green,
            ),
          );
        }
        
        // Clear form
        _sourceNameController.clear();
        _introduceController.clear();
        setState(() {
          _recordedAudioPath = null;
        });
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to register voice print. Please try again.'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      print("Voice print registration error: $e");
      setState(() {
        _isUploading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
      ),
      resizeToAvoidBottomInset: false, // Prevent keyboard from pushing content up
      body: GestureDetector(
        onTap: () {
          // Dismiss keyboard when tapping outside text fields
          FocusScope.of(context).unfocus();
        },
        child: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // User Info Section
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'User Information',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_username != null)
                      Row(
                        children: [
                          const Icon(Icons.person, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Username: $_username',
                            style: const TextStyle(fontSize: 16),
                          ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    if (_currentAgentName != null)
                      Row(
                        children: [
                          const Icon(Icons.smart_toy, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Current Agent: $_currentAgentName',
                              style: const TextStyle(fontSize: 16),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Voice Print Section
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Voice Print Registration',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Record a short voice snippet (5-10 seconds) to register your voice print for voice matching.',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 24),
                    
                    // Source Name
                    TextField(
                      controller: _sourceNameController,
                      decoration: const InputDecoration(
                        labelText: 'Your Name *',
                        hintText: 'Enter your name',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.person),
                      ),
                    ),
                    const SizedBox(height: 16),
                    
                    // Introduce (optional)
                    TextField(
                      controller: _introduceController,
                      decoration: const InputDecoration(
                        labelText: 'Description (Optional)',
                        hintText: 'Brief description about yourself',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.description),
                      ),
                      maxLines: 3,
                    ),
                    const SizedBox(height: 24),
                    
                    // Recording Section
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: [
                          if (_recordedAudioPath != null)
                            Row(
                              children: [
                                const Icon(Icons.check_circle, color: Colors.green),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Recording saved: ${_recordedAudioPath!.split('/').last}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            )
                          else
                            const Text(
                              'No recording yet',
                              style: TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                          const SizedBox(height: 16),
                          
                          // Record Button
                          ElevatedButton.icon(
                            onPressed: _isRecording ? null : _startRecording,
                            icon: Icon(_isRecording ? Icons.stop : Icons.mic),
                            label: Text(_isRecording ? 'Recording...' : 'Start Recording'),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 12,
                              ),
                              backgroundColor: _isRecording ? Colors.red : Colors.blue,
                            ),
                          ),
                          
                          if (_isRecording)
                            const Padding(
                              padding: EdgeInsets.only(top: 16),
                              child: Text(
                                'Recording... Speak clearly for 5-10 seconds',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontStyle: FontStyle.italic,
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    
                    // Upload Button
                    ElevatedButton(
                      onPressed: (_isUploading || _recordedAudioPath == null) 
                          ? null 
                          : _uploadAndRegisterVoicePrint,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        backgroundColor: Colors.green,
                        minimumSize: const Size(double.infinity, 50),
                      ),
                      child: _isUploading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : const Text(
                              'Register Voice Print',
                              style: TextStyle(fontSize: 16),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

