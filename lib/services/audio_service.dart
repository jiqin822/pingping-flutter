import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'opus_encoder.dart';

class AudioService {
  FlutterSoundRecorder? _recorder;
  final FlutterSoundPlayer _streamPlayer = FlutterSoundPlayer();
  bool _playbackStreamStarted = false;
  bool _isRecording = false;
  bool _isStopping = false; // Track if we're in the process of stopping
  bool _isEndingStream = false; // Track if we're ending the audio stream (waiting for buffer to drain)
  Timer? _audioChunkTimer;
  Timer? _sendingAudioTimer; // Timer to debounce sending indicator
  String? _tempFilePath;
  int _lastFilePosition = 0; // Track how much we've already sent
  final List<Uint8List> _opusBuffer = [];
  bool _isProcessingQueue = false;
  bool _decoderInitialized = false; // Track if decoder is initialized to avoid re-initializing
  static const int _framesPerChunk = 50; // 50 frames = ~3 seconds (50 * 60ms)

  Function()? onPlaybackComplete;
  Function(double)? onAudioLevel; // Callback for audio level (0.0 to 1.0)
  Function(bool)? onSendingAudio; // Callback for when audio is being sent (true) or not (false)

  // PCM buffer for accumulating samples before encoding to Opus
  // Frame size: 960 samples = 1920 bytes (16-bit PCM, mono)
  static const int _frameSizeSamples = 960; // 60ms at 16kHz
  static const int _frameSizeBytes = _frameSizeSamples * 2; // 16-bit = 2 bytes per sample
  Uint8List _pcmBuffer = Uint8List(0); // Buffer for accumulating PCM data
  int _pcmBufferLength = 0; // Current length of valid data in buffer
  
  // Opus encoder instance
  OpusEncoder? _opusEncoder;

  /// Centralized microphone permission request
  /// - Checks current status
  /// - Calls `Permission.microphone.request()` when needed
  /// - Returns true only if permission is granted
  Future<bool> _requestPermission() async {
    var status = await Permission.microphone.status;
    print("Current microphone permission status: $status");

    if (status.isGranted) {
      print("Microphone permission already granted");
      return true;
    }

    if (status.isPermanentlyDenied) {
      // iOS will not show the dialog again – user must go to Settings
      print("Microphone permission permanently denied. Please enable it in Settings.");
      // You can choose whether to open settings automatically here:
      // await openAppSettings();
      return false;
    }

    // For denied / limited / restricted / unknown → actually request
    print("Requesting microphone permission...");
    status = await Permission.microphone.request();
    print("Permission request result: $status");

    if (status.isGranted) {
      print("Microphone permission granted");
      return true;
    }

    if (status.isPermanentlyDenied) {
      print("Microphone permission permanently denied after request.");
    } else {
      print("Microphone permission denied by user.");
    }

    return false;
  }

  /// Public method used by the UI / Application to ask for permission proactively.
  /// This is what your `app.requestMicrophonePermission()` ends up calling.
  Future<bool> requestPermissionProactively() async {
    print("=== Requesting microphone permission proactively ===");
    return _requestPermission();
  }

  /// Initialize the recorder after permission has been granted.
  Future<void> _initializeRecorder({bool forceRecreate = false}) async {
    // If we already have a recorder and not forcing recreate, assume it's fine
    if (_recorder != null && !forceRecreate) {
      return;
    }

    // Close existing recorder if forcing recreate
    if (forceRecreate && _recorder != null) {
      try {
        await _recorder!.closeRecorder();
      } catch (e) {
        print("Error closing existing recorder: $e");
      }
      _recorder = null;
    }

    try {
      print("Opening FlutterSoundRecorder...");
      _recorder = FlutterSoundRecorder();
      await _recorder!.openRecorder();
      print("Recorder opened successfully");
    } catch (e) {
      print("Failed to open recorder: $e");
      _recorder = null; // Clear on failure
      throw Exception("Failed to initialize recorder: $e");
    }
  }

  Function(Uint8List)? _onAudioDataCallback;
  
  /// Start recording audio and periodically call [onAudioData] with audio bytes.
  Future<bool> startRecording(Function(Uint8List) onAudioData) async {
    _onAudioDataCallback = onAudioData;
    if (_isRecording) {
      print("Already recording, cannot start again");
      return false;
    }
    
    if (_isStopping) {
      print("Still stopping previous recording, please wait");
      return false;
    }

    print("=== Starting recording process ===");

    // Clear any leftover buffer data from previous recording session
    _pcmBuffer = Uint8List(0);
    _pcmBufferLength = 0;
    _lastFilePosition = 0;

    // 1. Ensure we have microphone permission
    final hasPermission = await _requestPermission();
    if (!hasPermission) {
      print("Cannot start recording - microphone permission not granted");
      return false;
    }

    // 2. Initialize recorder (open it) now that we have permission
    // Force recreate to ensure it's fresh (in case it was closed when switching modes)
    try {
      await _initializeRecorder(forceRecreate: true);
    } catch (e) {
      print("Error during recorder initialization: $e");
      return false;
    }

    try {
      // 3. Get temporary directory for recording
      final tempDir = await getTemporaryDirectory();
      // 
      // EXACT FORMAT FROM WEB EXAMPLE (test_page.html + recorder.js + opus-codec.js):
      // - Records PCM audio at 16kHz, mono
      // - Buffers PCM data in chunks
      // - When buffer has >= 960 samples, encodes exactly 960 samples to Opus
      // - Sends RAW OPUS FRAMES (not CAF, not WAV, not any container)
      // - Each WebSocket binary message = one Opus frame (960 samples = 60ms)
      // - Opus encoder settings:
      //   * Sample rate: 16000 Hz
      //   * Channels: 1 (mono)
      //   * Frame size: 960 samples (60ms at 16kHz)
      //   * Application: OPUS_APPLICATION_VOIP (2048)
      //   * Bitrate: 16000 bps
      //   * Complexity: 5
      //   * DTX: enabled
      //
      // SERVER EXPECTATIONS (from server code):
      // - connection.py line 299: Binary messages queued as raw Opus packets
      // - base.py line 270: Uses opuslib_next.Decoder(16000, 1)
      // - base.py line 279: Decodes each packet with frame size 960 samples
      //
      // CURRENT STATUS:
      // - Recording as PCM16 (correct)
      // - Need to encode PCM to Opus frames before sending
      // - Each frame must be exactly 960 samples of PCM encoded to Opus
      // - Send each Opus frame as a separate WebSocket binary message
      _tempFilePath = '${tempDir.path}/temp_recording.pcm';
      _lastFilePosition = 0; // Reset position tracker

      // 4. Initialize Opus encoder
      _opusEncoder = OpusEncoder();
      if (!_opusEncoder!.initialize()) {
        print("Warning: Failed to initialize Opus encoder. Audio will not be encoded.");
        // Continue anyway - encoding will fail gracefully
      }

      // 5. Start recording to file as PCM16
      await _recorder!.startRecorder(
        toFile: _tempFilePath,
        codec: Codec.pcm16, // Record as PCM - encode to Opus before sending
        sampleRate: 16000,
        numChannels: 1,
      );

      _isRecording = true;

      // 5. Periodically read only NEW audio data from the temp file
      // Use a shorter interval to ensure we capture data more frequently
      _audioChunkTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) async {
        if (!_isRecording) {
          timer.cancel();
          return;
        }

        try {
          if (_tempFilePath == null) return;
          final file = File(_tempFilePath!);
          if (await file.exists()) {
            final currentLength = await file.length();
            
            // Only send new data that we haven't sent yet
            if (currentLength > _lastFilePosition) {
              final randomAccessFile = await file.open();
              try {
                await randomAccessFile.setPosition(_lastFilePosition);
                final newData = await randomAccessFile.read(currentLength - _lastFilePosition);
                await randomAccessFile.close();
                
                if (newData.isNotEmpty) {
                  // Calculate audio level for visual indicator
                  _calculateAudioLevel(newData);
                  
                  // Process PCM data: buffer and encode to Opus frames
                  _processPcmData(newData, onAudioData);
                  _lastFilePosition = currentLength;
                }
              } catch (e) {
                print("Error reading audio chunk: $e");
                await randomAccessFile.close();
              }
            }
          }
        } catch (e) {
          print("Error reading audio chunk: $e");
        }
      });

      return true;
    } catch (e) {
      print("Failed to start recording: $e");
      _isRecording = false;
      return false;
    }
  }

  Future<void> stopRecording() async {
    if (!_isRecording) return;
    if (_isStopping) {
      print("Already stopping recording");
      return;
    }
    
    _isStopping = true; // Mark that we're stopping

    try {
      // First, cancel the timer to stop periodic reading
      _audioChunkTimer?.cancel();
      _audioChunkTimer = null;

      // Read any remaining data while recorder is still active
      // This ensures we get data that's already been written
      if (_tempFilePath != null && _onAudioDataCallback != null) {
        final file = File(_tempFilePath!);
        if (await file.exists()) {
          final currentLength = await file.length();
          if (currentLength > _lastFilePosition) {
            final randomAccessFile = await file.open();
            try {
              await randomAccessFile.setPosition(_lastFilePosition);
              final remainingData = await randomAccessFile.read(currentLength - _lastFilePosition);
              await randomAccessFile.close();
              
              if (remainingData.isNotEmpty) {
                _calculateAudioLevel(remainingData);
                _processPcmData(remainingData, _onAudioDataCallback!);
                _lastFilePosition = currentLength;
              }
            } catch (e) {
              print("Error reading remaining audio before stop: $e");
              await randomAccessFile.close();
            }
          }
        }
      }

      // Now stop the recorder - this will flush any internal buffers
      if (_recorder != null) {
        try {
          await _recorder!.stopRecorder();
        } catch (e) {
          print("Error stopping recorder: $e");
        }
      }
      
      _isRecording = false;
      
      // Wait for recorder to fully flush all data to file
      // Increase delay to ensure all buffered data is written
      await Future.delayed(const Duration(milliseconds: 300));
      
      // Clear audio level callback
      if (onAudioLevel != null) {
        onAudioLevel!(0.0);
      }
      
      // Clear sending audio callback and timer
      _sendingAudioTimer?.cancel();
      _sendingAudioTimer = null;
      if (onSendingAudio != null) {
        onSendingAudio!(false);
      }

      // Now read any final data that was flushed when stopping
      // Read multiple times to ensure we get all data that was written
      if (_tempFilePath != null && _onAudioDataCallback != null) {
        final file = File(_tempFilePath!);
        if (await file.exists()) {
          // Try reading remaining data up to 5 times with delays
          // This ensures we capture all data that was flushed when stopping
          for (int attempt = 0; attempt < 5; attempt++) {
            if (attempt > 0) {
              await Future.delayed(const Duration(milliseconds: 100));
            }
            
            final currentLength = await file.length();
            if (currentLength > _lastFilePosition) {
              final randomAccessFile = await file.open();
              try {
                await randomAccessFile.setPosition(_lastFilePosition);
                final remainingData = await randomAccessFile.read(currentLength - _lastFilePosition);
                await randomAccessFile.close();
                
                if (remainingData.isNotEmpty) {
                  // Calculate audio level for remaining data
                  _calculateAudioLevel(remainingData);
                  
                  // Process remaining PCM data (buffer and encode to Opus)
                  _processPcmData(remainingData, _onAudioDataCallback!);
                  _lastFilePosition = currentLength;
                  print("Read ${remainingData.length} bytes of remaining audio (attempt ${attempt + 1})");
                } else {
                  break; // No more data, exit loop
                }
              } catch (e) {
                print("Error reading remaining audio: $e");
                await randomAccessFile.close();
                break;
              }
            } else {
              // No new data this attempt, but try a few more times in case data is still being written
              if (attempt >= 2) {
                break; // After a few attempts with no new data, exit
              }
            }
          }
        }
      }
      
      // Flush any remaining buffered PCM data (pad to 960 samples if needed)
      if (_pcmBufferLength > 0 && _onAudioDataCallback != null) {
        _flushPcmBuffer(_onAudioDataCallback!);
      }
      
      // Send empty Opus frame as end signal (matching web example)
      if (_onAudioDataCallback != null) {
        _onAudioDataCallback!(Uint8List(0));
      }
      
      // Reset position tracker and buffer BEFORE clearing callback
      _lastFilePosition = 0;
      _pcmBuffer = Uint8List(0);
      _pcmBufferLength = 0;
      
      // Clear the callback
      _onAudioDataCallback = null;

      // Clean up temp file
      if (_tempFilePath != null) {
        final file = File(_tempFilePath!);
        if (await file.exists()) {
          await file.delete();
        }
        _tempFilePath = null;
      }
      
      // Close and reset the recorder to ensure it's ready for next recording
      if (_recorder != null) {
        try {
          await _recorder!.closeRecorder();
          _recorder = null;
          print("Recorder closed and reset");
        } catch (e) {
          print("Error closing recorder: $e");
          _recorder = null; // Reset anyway
        }
      }
      
      // Reset stopping flag
      _isStopping = false;
      print("Recording stopped and ready for next recording");
    } catch (e) {
      print("Failed to stop recording: $e");
      // Ensure recorder is reset even on error
      _isRecording = false;
      _isStopping = false;
      _recorder = null;
    }
  }

  /// Ensure stream player is initialized
  Future<void> _ensureStreamPlayer() async {
    if (!_streamPlayer.isOpen()) {
      await _streamPlayer.openPlayer();
      // Set volume from preferences
      await _loadAndSetVolume();
    }
  }

  /// Load volume from preferences and apply it
  Future<void> _loadAndSetVolume() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final volume = prefs.getDouble('tts_volume') ?? 1.0; // Default to 100%
      await setVolume(volume);
    } catch (e) {
      print("Error loading volume: $e");
      // Set to default if loading fails
      await setVolume(1.0);
    }
  }

  /// Set playback volume
  /// [volume] - Volume level from 0.0 (mute) to 1.0 (maximum)
  Future<void> setVolume(double volume) async {
    if (volume < 0.0) volume = 0.0;
    if (volume > 1.0) volume = 1.0;
    
    try {
      // Ensure player is open (but don't call _loadAndSetVolume to avoid recursion)
      if (!_streamPlayer.isOpen()) {
        await _streamPlayer.openPlayer();
      }
      
      await _streamPlayer.setVolume(volume);
      print("TTS volume set to: ${(volume * 100).toStringAsFixed(0)}%");
      
      // Save volume preference
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('tts_volume', volume);
    } catch (e) {
      print("Error setting volume: $e");
    }
  }

  /// Get current volume
  Future<double> getVolume() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getDouble('tts_volume') ?? 1.0;
    } catch (e) {
      return 1.0;
    }
  }

  /// Record audio to a specific file (for voice print)
  /// Returns the path to the recorded file
  Future<String?> recordToFile(String filePath, {int durationSeconds = 10}) async {
    if (_isRecording) {
      print("Already recording, cannot start file recording");
      return null;
    }
    
    if (_isStopping) {
      print("Still stopping previous recording, please wait");
      return null;
    }

    try {
      // Ensure we have microphone permission
      final hasPermission = await _requestPermission();
      if (!hasPermission) {
        print("Cannot start recording - microphone permission not granted");
        return null;
      }

      // Initialize recorder
      await _initializeRecorder(forceRecreate: true);

      // Use PCM16 codec with .pcm extension (same as existing recording code)
      // This is the most compatible format
      String finalFilePath = filePath;
      if (!filePath.toLowerCase().endsWith('.pcm')) {
        // Change extension to .pcm if it's not already
        finalFilePath = filePath.replaceAll(RegExp(r'\.[^.]+$'), '.pcm');
      }

      print("Recording with PCM16 codec to file: $finalFilePath");

      // Start recording to file (same approach as existing startRecording method)
      await _recorder!.startRecorder(
        toFile: finalFilePath,
        codec: Codec.pcm16, // PCM16 format - same as existing recording
        sampleRate: 16000,
        numChannels: 1,
      );

      _isRecording = true;
      print("Recording to file: $finalFilePath");

      // Record for specified duration
      await Future.delayed(Duration(seconds: durationSeconds));

      // Stop recording
      await stopRecording();

      // Verify file exists
      final file = File(finalFilePath);
      if (await file.exists()) {
        final fileSize = await file.length();
        print("Recording complete. File size: $fileSize bytes");
        return finalFilePath;
      } else {
        print("Recording file not found after recording");
        return null;
      }
    } catch (e) {
      print("Error recording to file: $e");
      _isRecording = false;
      return null;
    }
  }
  
  /// Start PCM playback stream if not already started
  Future<void> _startPlaybackStreamIfNeeded() async {
    if (_playbackStreamStarted) return;
    
    await _ensureStreamPlayer();
    
    await _streamPlayer.startPlayerFromStream(
      codec: Codec.pcm16,          // matches your PCM
      numChannels: 1,
      sampleRate: 16000,
      interleaved: false,            // non-interleaved (mono)
      bufferSize: 1024,
      onBufferUnderlow: () {
        // Called when playback buffer is empty (playback finished)
        if (_isEndingStream) {
          // We were waiting for the stream to end - now stop and notify
          _playbackStreamStarted = false;
          _isEndingStream = false;
          _decoderInitialized = false;
          _opusBuffer.clear();
          onPlaybackComplete?.call();
        }
      },
    );
    
    _playbackStreamStarted = true;
  }
  
  /// Feed PCM data to the stream
  void _feedPcmToStream(Uint8List pcmData) {
    if (!_playbackStreamStarted) return;
    if (pcmData.isEmpty) return;
    // Use uint8ListSink to feed data to the stream player
    _streamPlayer.uint8ListSink?.add(pcmData);
  }

  Future<void> playAudio(Uint8List audioData) async {
    try {
      // The server sends Opus-encoded audio chunks (individual frames)
      // Empty frame indicates end of stream
      if (audioData.isEmpty) {
        // End of stream: process all remaining frames and wait for buffer to drain
        // Don't stop immediately - let the buffer play out to avoid cutting off audio
        
        // Process all remaining frames in the buffer
        // Keep processing until buffer is empty and no processing is in progress
        int maxIterations = 100; // Safety limit to avoid infinite loop
        int iterations = 0;
        while ((_opusBuffer.isNotEmpty || _isProcessingQueue) && iterations < maxIterations) {
          iterations++;
          if (!_isProcessingQueue && _opusBuffer.isNotEmpty) {
            await _processAndQueueOpusBuffer();
          } else {
            // Wait for current processing to finish or for buffer to be populated
            await Future.delayed(const Duration(milliseconds: 10));
          }
        }
        
        // Wait a bit more to ensure all decoded PCM data is fed to the stream
        await Future.delayed(const Duration(milliseconds: 100));
        
        // Mark that we're ending the stream - onBufferUnderlow will handle cleanup
        _isEndingStream = true;
        
        // If there's no playback started, stop immediately
        if (!_playbackStreamStarted) {
          _isEndingStream = false;
          _decoderInitialized = false;
          _opusBuffer.clear();
          onPlaybackComplete?.call();
        }
        // Otherwise, let the buffer drain naturally and onBufferUnderlow will call onPlaybackComplete
        // Add a timeout fallback in case onBufferUnderlow doesn't fire
        Future.delayed(const Duration(seconds: 5), () {
          if (_isEndingStream) {
            print("Warning: onBufferUnderlow didn't fire, forcing cleanup");
            _playbackStreamStarted = false;
            _isEndingStream = false;
            _decoderInitialized = false;
            _opusBuffer.clear();
            onPlaybackComplete?.call();
          }
        });
        return;
      }
      
      // Regular Opus frame from server:
      _opusBuffer.add(audioData);
      
      // Start decoding as buffer grows, just like before
      if (_opusBuffer.length >= _framesPerChunk && !_isProcessingQueue) {
        await _processAndQueueOpusBuffer();
      } else if (_isEndingStream && !_isProcessingQueue && _opusBuffer.isNotEmpty) {
        // If we're ending the stream, process remaining frames even if less than chunk size
        await _processAndQueueOpusBuffer();
      }
    } catch (e) {
      print("Failed to play streaming audio: $e");
      _decoderInitialized = false;
      _playbackStreamStarted = false;
      _isEndingStream = false;
      onPlaybackComplete?.call();
    }
  }
  
  /// Process accumulated Opus frames and decode to PCM stream
  Future<void> _processAndQueueOpusBuffer() async {
    if (_opusBuffer.isEmpty || _isProcessingQueue) return;
    
    _isProcessingQueue = true;
    try {
      final chunkSize = _opusBuffer.length >= _framesPerChunk
          ? _framesPerChunk
          : _opusBuffer.length;

      final opusFrames = _opusBuffer.sublist(0, chunkSize);
      _opusBuffer.removeRange(0, chunkSize);

      // Initialize decoder once and reuse.
      _opusEncoder ??= OpusEncoder();
      if (!_decoderInitialized) {
        if (!_opusEncoder!.initializeDecoder()) {
          print("Failed to initialize Opus decoder");
          return;
        }
        _decoderInitialized = true;
      }

      // Decode Opus frames to PCM
      final pcmData = _opusEncoder!.decodeFrames(opusFrames);
      if (pcmData == null || pcmData.isEmpty) {
        print("Failed to decode Opus audio or empty result");
        return;
      }

      // Make sure playback stream exists and is running
      await _startPlaybackStreamIfNeeded();

      // Now, *instead of* writing WAV + queuing file, just push PCM into stream:
      _feedPcmToStream(pcmData);
    } catch (e) {
      print("Error processing Opus buffer: $e");
    } finally {
      _isProcessingQueue = false;
      if (_opusBuffer.isNotEmpty) {
        // Process remaining frames in background
        Future.microtask(_processAndQueueOpusBuffer);
      } else if (_isEndingStream) {
        // No more frames to process, but we're ending the stream
        // The buffer should drain naturally and onBufferUnderlow will be called
        // But if buffer is already empty, we might need to trigger it
        // Give it a moment to ensure all PCM data is fed
        Future.delayed(const Duration(milliseconds: 100), () {
          if (_isEndingStream && _playbackStreamStarted) {
            // Buffer should be draining, but if onBufferUnderlow hasn't fired yet,
            // it will when the buffer actually empties
          }
        });
      }
    }
  }
  
  /// Calculate audio level (RMS) from PCM data for visual indicator
  /// Returns a value between 0.0 (silence) and 1.0 (maximum)
  void _calculateAudioLevel(Uint8List pcmData) {
    if (pcmData.isEmpty || onAudioLevel == null) return;
    
    // PCM16: 16-bit signed integers (little-endian)
    // Calculate RMS (Root Mean Square) for audio level
    double sumSquares = 0.0;
    final sampleCount = pcmData.length ~/ 2; // 2 bytes per sample
    
    if (sampleCount == 0) return;
    
    for (int i = 0; i < pcmData.length - 1; i += 2) {
      // Read 16-bit signed integer (little-endian)
      final sample = (pcmData[i] | (pcmData[i + 1] << 8));
      final signedSample = sample > 32767 ? sample - 65536 : sample;
      final normalized = signedSample / 32768.0; // Normalize to -1.0 to 1.0
      sumSquares += normalized * normalized;
    }
    
    final rms = (sumSquares / sampleCount);
    final level = (rms * 10.0).clamp(0.0, 1.0); // Amplify and clamp to 0-1
    
    onAudioLevel!(level);
  }

  /// Process incoming PCM data: buffer and encode to Opus frames
  /// Matches web example: recorder.js processPCMBuffer() and encodeAndSendOpus()
  void _processPcmData(Uint8List pcmData, Function(Uint8List) onAudioData) {
    // Append new PCM data to buffer
    final newBuffer = Uint8List(_pcmBufferLength + pcmData.length);
    if (_pcmBufferLength > 0) {
      newBuffer.setRange(0, _pcmBufferLength, _pcmBuffer);
    }
    newBuffer.setRange(_pcmBufferLength, _pcmBufferLength + pcmData.length, pcmData);
    _pcmBuffer = newBuffer;
    _pcmBufferLength = newBuffer.length;
    
    // Process complete frames (960 samples = 1920 bytes)
    while (_pcmBufferLength >= _frameSizeBytes) {
      // Extract exactly 960 samples (1920 bytes)
      final framePcm = _pcmBuffer.sublist(0, _frameSizeBytes);
      
      // Encode to Opus
      final opusFrame = _encodePcmToOpus(framePcm);
      if (opusFrame != null && opusFrame.isNotEmpty) {
        // Notify that we're sending audio
        onSendingAudio?.call(true);
        // Send Opus frame as separate WebSocket binary message
        onAudioData(opusFrame);
        print("Sent Opus frame: ${opusFrame.length} bytes");
        // Reset sending state after a delay (cancel previous timer if exists)
        _sendingAudioTimer?.cancel();
        _sendingAudioTimer = Timer(const Duration(milliseconds: 100), () {
          onSendingAudio?.call(false);
        });
      }
      
      // Remove processed frame from buffer
      final remainingLength = _pcmBufferLength - _frameSizeBytes;
      if (remainingLength > 0) {
        final remaining = _pcmBuffer.sublist(_frameSizeBytes, _pcmBufferLength);
        _pcmBuffer = Uint8List.fromList(remaining);
      } else {
        _pcmBuffer = Uint8List(0);
      }
      _pcmBufferLength = remainingLength;
    }
  }
  
  /// Flush remaining PCM buffer (pad to 960 samples if needed)
  /// Matches web example: recorder.js encodeAndSendOpus() when stopping
  void _flushPcmBuffer(Function(Uint8List) onAudioData) {
    if (_pcmBufferLength == 0) return;
    
    // Create a frame-sized buffer and pad with zeros if needed
    final framePcm = Uint8List(_frameSizeBytes);
    if (_pcmBufferLength > 0) {
      // Copy available data (up to available length)
      final copyLength = _pcmBufferLength < _frameSizeBytes ? _pcmBufferLength : _frameSizeBytes;
      framePcm.setRange(0, copyLength, _pcmBuffer.sublist(0, copyLength));
      // Rest is already zeros (default initialization)
    }
    
    // Encode to Opus (even if padded)
    final opusFrame = _encodePcmToOpus(framePcm);
    if (opusFrame != null && opusFrame.isNotEmpty) {
      // Notify that we're sending audio
      onSendingAudio?.call(true);
      onAudioData(opusFrame);
      print("Sent final Opus frame (padded): ${opusFrame.length} bytes");
      // Reset sending state after a delay (cancel previous timer if exists)
      _sendingAudioTimer?.cancel();
      _sendingAudioTimer = Timer(const Duration(milliseconds: 100), () {
        onSendingAudio?.call(false);
      });
    }
    
    _pcmBuffer = Uint8List(0);
    _pcmBufferLength = 0;
  }
  
  /// Encode 960 samples of PCM16 to Opus frame
  /// Matches web example: opus-codec.js encode() method
  /// 
  /// Opus encoder settings (from opus-codec.js):
  /// - Sample rate: 16000 Hz
  /// - Channels: 1 (mono)
  /// - Frame size: 960 samples (60ms at 16kHz)
  /// - Application: OPUS_APPLICATION_VOIP (2048)
  /// - Bitrate: 16000 bps
  /// - Complexity: 5
  /// - DTX: enabled
  Uint8List? _encodePcmToOpus(Uint8List pcmFrame) {
    // Validate frame size
    if (pcmFrame.length != _frameSizeBytes) {
      print("Error: PCM frame size mismatch. Expected $_frameSizeBytes bytes, got ${pcmFrame.length}");
      return null;
    }
    
    // Initialize encoder if needed
    if (_opusEncoder == null) {
      _opusEncoder = OpusEncoder();
      if (!_opusEncoder!.initialize()) {
        print("Error: Failed to initialize Opus encoder");
        return null;
      }
    }
    
    // Encode PCM frame to Opus
    final opusFrame = _opusEncoder!.encode(pcmFrame);
    if (opusFrame == null) {
      print("Error: Opus encoding failed");
      return null;
    }
    
    return opusFrame;
  }

  /// Safely delete a temporary file, handling errors gracefully
  Future<void> _deleteTempFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      // File may have already been deleted or doesn't exist - this is fine
      // Silently ignore the error to avoid cluttering logs
    }
  }


  void dispose() {
    _recorder?.closeRecorder();
    _audioChunkTimer?.cancel();
    _sendingAudioTimer?.cancel();
    _opusBuffer.clear();
    _isEndingStream = false;
    if (_playbackStreamStarted) {
      _streamPlayer.stopPlayer();
    }
    _streamPlayer.closePlayer();
    _opusEncoder?.dispose();
    _opusEncoder = null;
  }
}
