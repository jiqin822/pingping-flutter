import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:device_info_plus/device_info_plus.dart';
import '../services/application.dart';
import '../services/device_registration.dart';
import '../services/auth_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _serverURLController = TextEditingController();
  final TextEditingController _authTokenController = TextEditingController();
  final TextEditingController _deviceNameController = TextEditingController();
  final TextEditingController _deviceMacController = TextEditingController();
  final TextEditingController _agentIdController = TextEditingController();
  final TextEditingController _activationCodeController = TextEditingController();
  String _selectedLanguage = 'en';
  String _deviceId = 'Unknown';
  String _clientId = 'Unknown';
  bool _isRegistering = false;
  bool _isBinding = false;
  bool _isRegistered = false;
  String? _receivedActivationCode; // Activation code received from server
  List<Agent> _availableAgents = [];
  Agent? _selectedAgent;
  bool _isLoadingAgents = false;
  String? _agentsError;
  String? _username;
  double _ttsVolume = 1.0; // TTS volume (0.0 to 1.0)
  
  final List<Map<String, String>> _languages = [
    {'code': 'en', 'name': 'English'},
    {'code': 'zh', 'name': '中文'},
    {'code': 'ja', 'name': '日本語'},
  ];
  
  @override
  void initState() {
    super.initState();
    _loadSettings(); // This will also call _loadDeviceInfo()
    _checkRegistrationStatus();
    _loadUsername();
  }

  Future<void> _loadUsername() async {
    final username = await AuthService.getUsername();
    setState(() {
      _username = username;
    });
  }
  
  Future<void> _checkRegistrationStatus() async {
    final isRegistered = await DeviceRegistration.isDeviceRegistered();
    final agentId = await DeviceRegistration.getAgentId();
    final activationCode = await DeviceRegistration.getActivationCode();
    
    setState(() {
      _isRegistered = isRegistered;
      if (agentId != null) {
        _agentIdController.text = agentId;
      }
      if (activationCode != null) {
        _activationCodeController.text = activationCode;
        _receivedActivationCode = activationCode;
      }
    });
    
    // If device is registered, fetch agents to show current selection
    if (isRegistered) {
      await _fetchAgents();
    }
  }
  
  @override
  void dispose() {
    _serverURLController.dispose();
    _authTokenController.dispose();
    _deviceNameController.dispose();
    _deviceMacController.dispose();
    _agentIdController.dispose();
    _activationCodeController.dispose();
    super.dispose();
  }
  
  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _serverURLController.text = prefs.getString('serverURL') ?? 'ws://192.168.86.174:8000/xiaozhi/v1/';
      _authTokenController.text = prefs.getString('authToken') ?? '';
      // Load saved values, but _loadDeviceInfo will auto-fill with real device info if not set
      _deviceNameController.text = prefs.getString('deviceName') ?? '';
      _deviceMacController.text = prefs.getString('deviceMac') ?? '';
      _selectedLanguage = prefs.getString('language') ?? 'en';
      _agentIdController.text = prefs.getString('agent_id') ?? '';
      _activationCodeController.text = prefs.getString('activation_code') ?? '';
      _ttsVolume = prefs.getDouble('tts_volume') ?? 1.0;
    });
    
    // Load device info after loading settings (will auto-fill if empty)
    await _loadDeviceInfo();
  }
  
  Future<void> _loadDeviceInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final deviceInfo = DeviceInfoPlugin();
    
    try {
      if (await deviceInfo.iosInfo.then((_) => true).catchError((_) => false)) {
        final iosInfo = await deviceInfo.iosInfo;
        setState(() {
          _deviceId = iosInfo.identifierForVendor ?? 'Unknown';
        });
        
        // Get real device name (e.g., "Barbara's iPhone")
        final deviceName = iosInfo.name;
        if (deviceName.isNotEmpty) {
          // Only update if not already set by user
          final savedName = prefs.getString('deviceName');
          if (savedName == null || savedName.isEmpty || savedName == 'Flutter Device') {
            setState(() {
              _deviceNameController.text = deviceName;
            });
            await prefs.setString('deviceName', deviceName);
          }
        }
        
        // Generate MAC address from identifierForVendor
        // iOS doesn't allow direct MAC address access, so we use identifierForVendor
        // and format it as a MAC address (AA:BB:CC:DD:EE:FF format)
        final identifier = iosInfo.identifierForVendor;
        if (identifier != null) {
          // Convert UUID to MAC-like format
          // Take first 12 hex characters and format as MAC address
          final macAddress = _generateMacFromIdentifier(identifier);
          final savedMac = prefs.getString('deviceMac');
          if (savedMac == null || savedMac.isEmpty || savedMac == 'AA:BB:CC:DD:EE:FF') {
            setState(() {
              _deviceMacController.text = macAddress;
            });
            await prefs.setString('deviceMac', macAddress);
          }
        }
      } else {
        final androidInfo = await deviceInfo.androidInfo;
        setState(() {
          _deviceId = androidInfo.id;
        });
        
        // Get real device name for Android
        final deviceName = androidInfo.model ?? androidInfo.device ?? 'Android Device';
        final savedName = prefs.getString('deviceName');
        if (savedName == null || savedName.isEmpty || savedName == 'Flutter Device') {
          setState(() {
            _deviceNameController.text = deviceName;
          });
          await prefs.setString('deviceName', deviceName);
        }
        
        // For Android, we can try to get MAC address, but it's also restricted
        // Use device ID formatted as MAC
        final macAddress = _generateMacFromIdentifier(androidInfo.id);
        final savedMac = prefs.getString('deviceMac');
        if (savedMac == null || savedMac.isEmpty || savedMac == 'AA:BB:CC:DD:EE:FF') {
          setState(() {
            _deviceMacController.text = macAddress;
          });
          await prefs.setString('deviceMac', macAddress);
        }
      }
      
      setState(() {
        _clientId = prefs.getString('clientId') ?? 'Unknown';
      });
    } catch (e) {
      print("Failed to load device info: $e");
    }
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
  
  Future<void> _registerDevice() async {
    setState(() {
      _isRegistering = true;
    });

    try {
      final macAddress = _deviceMacController.text.trim();
      
      // Step 1: Get activation code from OTA endpoint (recommended method)
      final activationCode = await DeviceRegistration.getActivationCodeFromOTA(macAddress);
      
      // Fallback to register endpoint if OTA fails
      final finalActivationCode = activationCode ?? await DeviceRegistration.registerDevice(macAddress);
      
      if (finalActivationCode == null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Device registration failed. Check server URL and try again.')),
          );
        }
        setState(() {
          _isRegistering = false;
        });
        return;
      }

      // Show activation code to user
      setState(() {
        _receivedActivationCode = finalActivationCode;
        _activationCodeController.text = finalActivationCode; // Pre-fill the code
        _isRegistering = false;
      });

      // Automatically fetch agents after successful registration
      await _fetchAgents();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device registered! Activation code received.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      print("Registration error: $e");
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Registration error: $e')),
        );
      }
      setState(() {
        _isRegistering = false;
      });
    }
  }

  Future<void> _fetchAgents() async {
    setState(() {
      _isLoadingAgents = true;
      _agentsError = null;
    });

    try {
      final agents = await DeviceRegistration.fetchAvailableAgents();
      setState(() {
        _availableAgents = agents;
        _isLoadingAgents = false;
        
        // Debug: Print agent names to verify parsing
        for (var agent in agents) {
          print("Agent - ID: ${agent.id}, Name: ${agent.name}");
        }
        
        // If there's only one agent, auto-select it
        if (agents.length == 1) {
          _selectedAgent = agents[0];
          _agentIdController.text = agents[0].id;
        } else if (agents.isNotEmpty && _selectedAgent == null && _agentIdController.text.isNotEmpty) {
          // Try to match existing agent ID
          final existingId = _agentIdController.text.trim();
          try {
            _selectedAgent = agents.firstWhere(
              (agent) => agent.id == existingId,
            );
            if (_selectedAgent != null) {
              _agentIdController.text = _selectedAgent!.id;
            }
          } catch (e) {
            // Agent ID not found in list, leave selection empty
            _selectedAgent = null;
          }
        } else if (agents.isNotEmpty && _selectedAgent == null) {
          // No existing selection, select first agent by default
          _selectedAgent = agents[0];
          _agentIdController.text = agents[0].id;
        }
      });
    } catch (e) {
      print("Error fetching agents: $e");
      setState(() {
        _isLoadingAgents = false;
        _agentsError = e.toString();
      });
      
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to fetch agents: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _bindDevice() async {
    // Use selected agent ID if available, otherwise fall back to text field
    final agentId = _selectedAgent?.id ?? _agentIdController.text.trim();
    
    if (agentId.isEmpty || _activationCodeController.text.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select an Agent and enter Activation Code')),
        );
      }
      return;
    }

    setState(() {
      _isBinding = true;
    });

    try {
      // Step 2: Bind device to agent
      final success = await DeviceRegistration.bindDeviceToAgent(
        agentId,
        _activationCodeController.text.trim(),
      );

      if (!success) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Device binding failed. Check Agent ID, Activation Code, and Auth Token.')),
          );
        }
        setState(() {
          _isBinding = false;
        });
        return;
      }

      // Success
      setState(() {
        _isRegistered = true;
        _isBinding = false;
      });

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device bound to agent successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      print("Binding error: $e");
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Binding error: $e')),
        );
      }
      setState(() {
        _isBinding = false;
      });
    }
  }

  Future<void> _rebindDevice() async {
    // Use selected agent ID if available, otherwise fall back to text field
    final agentId = _selectedAgent?.id ?? _agentIdController.text.trim();
    
    if (agentId.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select an Agent')),
        );
      }
      return;
    }

    setState(() {
      _isBinding = true;
    });

    try {
      // Step 1: Unbind device from current agent
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unbinding device from current agent...')),
        );
      }
      
      final unbound = await DeviceRegistration.unbindDevice();
      if (!unbound) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to unbind device. It may not be bound to any agent.'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        // Continue anyway - device might not be bound
      }

      // Step 2: Re-register device to get new activation code
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Re-registering device to get new activation code...')),
        );
      }
      
      final prefs = await SharedPreferences.getInstance();
      final deviceMac = prefs.getString('deviceMac') ?? 'AA:BB:CC:DD:EE:FF';
      
      // Try OTA endpoint first, fallback to register endpoint
      final newActivationCode = await DeviceRegistration.getActivationCodeFromOTA(deviceMac) 
          ?? await DeviceRegistration.registerDevice(deviceMac);
      if (newActivationCode == null || newActivationCode.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to re-register device. Please try again.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        setState(() {
          _isBinding = false;
        });
        return;
      }

      // Update activation code in UI
      setState(() {
        _activationCodeController.text = newActivationCode;
        _receivedActivationCode = newActivationCode;
      });

      // Step 3: Bind device to new agent
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Binding device to new agent...')),
        );
      }
      
      final success = await DeviceRegistration.bindDeviceToAgent(
        agentId,
        newActivationCode,
      );

      if (!success) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Device binding failed. Check Agent ID and Auth Token.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        setState(() {
          _isBinding = false;
        });
        return;
      }

      // Step 4: Reconnect WebSocket to use the new agent
      if (context.mounted) {
        final app = Provider.of<Application>(context, listen: false);
        app.protocolService.disconnect();
        
        // Wait a bit before reconnecting
        await Future.delayed(const Duration(milliseconds: 500));
        await app.start();
      }

      // Success - refresh agent selection to show new agent
      await _fetchAgents();

      setState(() {
        _isBinding = false;
      });

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device switched to new agent successfully! Reconnecting...'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      print("Rebinding error: $e");
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Rebinding error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      setState(() {
        _isBinding = false;
      });
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('serverURL', _serverURLController.text);
    
    if (_authTokenController.text.isNotEmpty) {
      await prefs.setString('authToken', _authTokenController.text);
    }
    
    await prefs.setString('deviceName', _deviceNameController.text);
    await prefs.setString('deviceMac', _deviceMacController.text);
    await prefs.setString('language', _selectedLanguage);
    await prefs.setDouble('tts_volume', _ttsVolume);
    
    // Apply volume to audio service and reconnect with new settings
    final app = Provider.of<Application>(context, listen: false);
    await app.audioService.setVolume(_ttsVolume);
    app.protocolService.disconnect();
    
    // Wait a bit before reconnecting
    await Future.delayed(const Duration(milliseconds: 500));
    await app.start();
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
            },
            child: const Text(
              'Done',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
      resizeToAvoidBottomInset: false, // Prevent keyboard from pushing content up
      body: GestureDetector(
        onTap: () {
          // Dismiss keyboard when tapping outside text fields
          FocusScope.of(context).unfocus();
        },
        child: ListView(
        children: [
          // Server Configuration
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Server Configuration',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _serverURLController,
                  decoration: const InputDecoration(
                    labelText: 'Server URL',
                    border: OutlineInputBorder(),
                  ),
                  autocorrect: false,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _authTokenController,
                  decoration: const InputDecoration(
                    labelText: 'Auth Token (optional)',
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                  autocorrect: false,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _deviceNameController,
                  decoration: const InputDecoration(
                    labelText: 'Device Name',
                    border: OutlineInputBorder(),
                    helperText: 'Name shown to server',
                  ),
                  autocorrect: false,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _deviceMacController,
                  decoration: const InputDecoration(
                    labelText: 'Device MAC Address',
                    border: OutlineInputBorder(),
                    helperText: 'Format: AA:BB:CC:DD:EE:FF',
                  ),
                  autocorrect: false,
                ),
              ],
            ),
          ),
          
          const Divider(),
          
          // Language
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Language',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  value: _selectedLanguage,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                  items: _languages.map((lang) {
                    return DropdownMenuItem<String>(
                      value: lang['code'],
                      child: Text(lang['name']!),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _selectedLanguage = value;
                      });
                    }
                  },
                ),
              ],
            ),
          ),
          
          const Divider(),
          
          // Audio Settings
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Audio Settings',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.volume_up, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TTS Volume: ${(_ttsVolume * 100).toStringAsFixed(0)}%',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Slider(
                            value: _ttsVolume,
                            min: 0.0,
                            max: 1.0,
                            divisions: 20,
                            label: '${(_ttsVolume * 100).toStringAsFixed(0)}%',
                            onChanged: (double value) async {
                              setState(() {
                                _ttsVolume = value;
                              });
                              // Apply volume immediately
                              final app = Provider.of<Application>(context, listen: false);
                              await app.audioService.setVolume(value);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.volume_mute, size: 18),
                      label: const Text('Mute'),
                      onPressed: () async {
                        setState(() {
                          _ttsVolume = 0.0;
                        });
                        final app = Provider.of<Application>(context, listen: false);
                        await app.audioService.setVolume(0.0);
                      },
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.volume_down, size: 18),
                      label: const Text('50%'),
                      onPressed: () async {
                        setState(() {
                          _ttsVolume = 0.5;
                        });
                        final app = Provider.of<Application>(context, listen: false);
                        await app.audioService.setVolume(0.5);
                      },
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.volume_up, size: 18),
                      label: const Text('100%'),
                      onPressed: () async {
                        setState(() {
                          _ttsVolume = 1.0;
                        });
                        final app = Provider.of<Application>(context, listen: false);
                        await app.audioService.setVolume(1.0);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          
          const Divider(),
          
          // Device Info
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Device Info',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Device ID'),
                    Text(
                      _deviceId,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Client ID'),
                    Text(
                      _clientId,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          
          const Divider(),
          
          // Device Registration
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Device Registration',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_isRegistered)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.green,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Registered',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (!_isRegistered)
                  const Text(
                    'Register your device to bind it to an agent. This is a one-time setup.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                if (_isRegistered)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Device is registered and bound to an agent.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(height: 8),
                      // Show current agent info
                      if (_selectedAgent != null)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            border: Border.all(color: Colors.blue.shade200),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Current Agent: ${_selectedAgent!.name}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'ID: ${_selectedAgent!.id}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey[600],
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  await _fetchAgents();
                                  // Scroll to agent selection or show it
                                },
                                icon: const Icon(Icons.swap_horiz, size: 18),
                                label: const Text('Change Agent'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (_agentIdController.text.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            border: Border.all(color: Colors.blue.shade200),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Current Agent ID:',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _agentIdController.text,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey[600],
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  await _fetchAgents();
                                },
                                icon: const Icon(Icons.swap_horiz, size: 18),
                                label: const Text('Change Agent'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                    ],
                  ),
                const SizedBox(height: 16),
                // Step 1: Register device button
                if (!_isRegistered && _receivedActivationCode == null)
                  ElevatedButton(
                    onPressed: _isRegistering ? null : () => _registerDevice(),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      backgroundColor: Colors.blue,
                    ),
                    child: _isRegistering
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Step 1: Register Device'),
                  ),
                
                // Show agent selection for registered devices or during registration
                if (_isRegistered || (_receivedActivationCode != null && !_isRegistered)) ...[
                  // Show activation code info if available
                  if (_receivedActivationCode != null && !_isRegistered)
                    ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          border: Border.all(color: Colors.green),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Activation Code Received:',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _receivedActivationCode!,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'monospace',
                                color: Colors.green,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Enter this code in the web UI or use it below to bind to an agent.',
                              style: TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    ],
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      border: Border.all(color: Colors.green),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Activation Code Received:',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _receivedActivationCode!,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                            color: Colors.green,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Enter this code in the web UI or use it below to bind to an agent.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Agent selection dropdown
                  if (_isLoadingAgents)
                    const Padding(
                      padding: EdgeInsets.all(16.0),
                      child: Center(
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (_agentsError != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            border: Border.all(color: Colors.red),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Error loading agents: $_agentsError',
                                style: const TextStyle(color: Colors.red),
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton(
                                onPressed: _fetchAgents,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Or enter Agent ID manually:',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _agentIdController,
                          decoration: const InputDecoration(
                            labelText: 'Agent ID',
                            border: OutlineInputBorder(),
                            helperText: 'Enter the agent ID manually',
                          ),
                          autocorrect: false,
                        ),
                      ],
                    )
                  else if (_availableAgents.isEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50,
                            border: Border.all(color: Colors.orange),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'No agents available. Make sure you have set an Auth Token and are logged in.',
                                style: TextStyle(color: Colors.orange),
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton(
                                onPressed: _fetchAgents,
                                child: const Text('Refresh Agents'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Or enter Agent ID manually:',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _agentIdController,
                          decoration: const InputDecoration(
                            labelText: 'Agent ID',
                            border: OutlineInputBorder(),
                            helperText: 'Enter the agent ID manually',
                          ),
                          autocorrect: false,
                        ),
                      ],
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButtonFormField<Agent>(
                          value: _selectedAgent,
                          decoration: InputDecoration(
                            labelText: _isRegistered ? 'Select New Agent' : 'Select Agent',
                            border: const OutlineInputBorder(),
                            helperText: _isRegistered 
                                ? 'Choose a different agent to rebind this device'
                                : 'Choose the agent to bind this device to',
                            hintText: _selectedAgent == null ? 'Select an agent' : null,
                          ),
                          selectedItemBuilder: (BuildContext context) {
                            // This builder is used to show the selected item when dropdown is closed
                            return _availableAgents.map<Widget>((Agent agent) {
                              // Show agent name prominently
                              return Text(
                                agent.name.isNotEmpty ? agent.name : agent.id,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                                overflow: TextOverflow.ellipsis,
                              );
                            }).toList();
                          },
                          items: _availableAgents.map((agent) {
                            return DropdownMenuItem<Agent>(
                              value: agent,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    agent.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'ID: ${agent.id}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                          onChanged: (agent) {
                            if (agent != null) {
                              setState(() {
                                _selectedAgent = agent;
                                _agentIdController.text = agent.id;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: _fetchAgents,
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Refresh'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  // Show activation code field only if not registered or during initial registration
                  if (!_isRegistered)
                    ...[
                      TextField(
                        controller: _activationCodeController,
                        decoration: const InputDecoration(
                          labelText: 'Activation Code',
                          border: OutlineInputBorder(),
                          helperText: 'Enter the activation code shown above (or from web UI)',
                        ),
                        autocorrect: false,
                      ),
                      const SizedBox(height: 16),
                    ],
                  // Bind button for initial registration
                  if (!_isRegistered)
                    ElevatedButton(
                      onPressed: _isBinding ? null : () => _bindDevice(),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        backgroundColor: Colors.green,
                      ),
                      child: _isBinding
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Step 2: Bind to Agent'),
                    ),
                  // Rebind button for registered devices
                  if (_isRegistered)
                    ...[
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _isBinding ? null : () => _rebindDevice(),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          backgroundColor: Colors.blue,
                        ),
                        child: _isBinding
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Rebind to Selected Agent'),
                      ),
                    ],
                ],
              ],
            ),
          ),
          
          const Divider(),
          
          // Account Section
          if (_username != null)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Account',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Logged in as:',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _username!,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Logout'),
                              content: const Text('Are you sure you want to logout?'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context, false),
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Logout'),
                                ),
                              ],
                            ),
                          );
                          
                          if (confirm == true) {
                            await AuthService.logout();
                            if (context.mounted) {
                              // Navigate to login screen
                              Navigator.of(context).pushNamedAndRemoveUntil(
                                '/login',
                                (route) => false,
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.logout, size: 18),
                        label: const Text('Logout'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          
          if (_username != null) const Divider(),
          
          // Save Button
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: ElevatedButton(
              onPressed: () async {
                await _saveSettings();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Settings saved and reconnecting...')),
                  );
                  Navigator.pop(context);
                }
              },
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: const Text('Save and Reconnect'),
            ),
          ),
        ],
        ),
      ),
    );
  }
}

