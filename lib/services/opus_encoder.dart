import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

/// Opus encoder using FFI to call libopus
/// Matches web example: opus-codec.js
class OpusEncoder {
  static const int sampleRate = 16000;
  static const int channels = 1; // mono
  static const int frameSize = 960; // 60ms at 16kHz
  static const int application = 2048; // OPUS_APPLICATION_VOIP
  static const int bitrate = 16000; // 16kbps
  static const int complexity = 5;
  static const int dtx = 1; // enabled
  static const int maxPacketSize = 4000; // bytes

  DynamicLibrary? _libopus;
  Pointer<Void>? _encoder;
  Pointer<Void>? _decoder;
  Pointer<Uint8>? _outputBuffer;
  Pointer<Int16>? _decodeBuffer;
  bool _initialized = false;
  bool _decoderInitialized = false;

  /// Initialize the Opus encoder
  /// Returns true if successful, false otherwise
  bool initialize() {
    if (_initialized) return true;

    try {
      // Try to load libopus
      // On iOS, opus-ios pod provides libopus
      // On macOS, we might need to use homebrew's libopus
      if (Platform.isIOS) {
        // iOS: opus-ios pod provides opus.framework
        // Try different loading strategies
        try {
          // First try: opus-ios provides opus.framework
          _libopus = DynamicLibrary.open('opus.framework/opus');
        } catch (e) {
          try {
            // Second try: use process symbols (for statically linked libraries)
            _libopus = DynamicLibrary.process();
          } catch (e2) {
            try {
              // Third try: common dynamic library name
              _libopus = DynamicLibrary.open('libopus.dylib');
            } catch (e3) {
              print("Failed to load libopus on iOS. Tried: opus.framework/opus, DynamicLibrary.process(), libopus.dylib");
              print("Errors: $e, $e2, $e3");
              print("Note: opus-ios pod provides opus.framework. Ensure it's properly linked in Xcode.");
              return false;
            }
          }
        }
      } else if (Platform.isMacOS) {
        // macOS: try common homebrew location
        try {
          _libopus = DynamicLibrary.open('/opt/homebrew/lib/libopus.dylib');
        } catch (e) {
          try {
            _libopus = DynamicLibrary.open('/usr/local/lib/libopus.dylib');
          } catch (e2) {
            print("Failed to load libopus on macOS: $e, $e2");
            print("Please install libopus: brew install opus");
            return false;
          }
        }
      } else if (Platform.isAndroid) {
        // Android: libopus should be in the app's native libraries
        try {
          _libopus = DynamicLibrary.open('libopus.so');
        } catch (e) {
          print("Failed to load libopus on Android: $e");
          return false;
        }
      } else {
        print("Unsupported platform for Opus encoding");
        return false;
      }

      // Get function pointers
      final opusEncoderGetSize = _libopus!.lookupFunction<
          Int32 Function(Int32),
          int Function(int)>('opus_encoder_get_size');

      final opusEncoderInit = _libopus!.lookupFunction<
          Int32 Function(Pointer<Void>, Uint32, Int32, Int32),
          int Function(Pointer<Void>, int, int, int)>('opus_encoder_init');

      final opusEncoderCtl = _libopus!.lookupFunction<
          Int32 Function(Pointer<Void>, Int32, Int32),
          int Function(Pointer<Void>, int, int)>('opus_encoder_ctl');

      // Allocate encoder
      final encoderSize = opusEncoderGetSize(channels);
      _encoder = malloc<Uint8>(encoderSize).cast<Void>();

      // Initialize encoder
      final initResult = opusEncoderInit(_encoder!, sampleRate, channels, application);
      if (initResult < 0) {
        print("Opus encoder init failed: $initResult");
        malloc.free(_encoder!);
        _encoder = null;
        return false;
      }

      // Set encoder parameters
      // OPUS_SET_BITRATE = 4002
      opusEncoderCtl(_encoder!, 4002, bitrate);
      
      // OPUS_SET_COMPLEXITY = 4010
      opusEncoderCtl(_encoder!, 4010, complexity);
      
      // OPUS_SET_DTX = 4016
      opusEncoderCtl(_encoder!, 4016, dtx);

      // Allocate output buffer
      _outputBuffer = malloc<Uint8>(maxPacketSize);

      _initialized = true;
      print("Opus encoder initialized successfully");
      return true;
    } catch (e, stackTrace) {
      print("Error initializing Opus encoder: $e");
      print("Stack trace: $stackTrace");
      return false;
    }
  }

  /// Encode a PCM frame (960 samples = 1920 bytes) to Opus
  /// Returns the encoded Opus frame, or null on error
  Uint8List? encode(Uint8List pcmFrame) {
    if (!_initialized || _encoder == null || _outputBuffer == null) {
      if (!initialize()) {
        return null;
      }
    }

    if (pcmFrame.length != frameSize * 2) {
      print("Error: PCM frame size mismatch. Expected ${frameSize * 2} bytes, got ${pcmFrame.length}");
      return null;
    }

    try {
      // Get encode function
      final opusEncode = _libopus!.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Int16>, Int32, Pointer<Uint8>, Int32),
          int Function(Pointer<Void>, Pointer<Int16>, int, Pointer<Uint8>, int)>('opus_encode');

      // Allocate memory for PCM data (as Int16 array)
      final pcmPtr = malloc<Int16>(frameSize);
      
      // Copy PCM data to native memory
      // PCM16 is little-endian: low byte first, then high byte
      final pcmNative = pcmPtr.asTypedList(frameSize);
      final pcmBytes = pcmFrame.buffer.asByteData();
      for (int i = 0; i < frameSize; i++) {
        // Read Int16 from little-endian bytes
        pcmNative[i] = pcmBytes.getInt16(i * 2, Endian.little);
      }

      // Encode
      final encodedLength = opusEncode(
        _encoder!,
        pcmPtr,
        frameSize,
        _outputBuffer!,
        maxPacketSize,
      );

      // Free PCM memory
      malloc.free(pcmPtr);

      if (encodedLength < 0) {
        print("Opus encoding failed: $encodedLength");
        return null;
      }

      // Copy encoded data
      final opusFrame = Uint8List(encodedLength);
      final outputNative = _outputBuffer!.asTypedList(encodedLength);
      opusFrame.setRange(0, encodedLength, outputNative);

      return opusFrame;
    } catch (e, stackTrace) {
      print("Error encoding Opus frame: $e");
      print("Stack trace: $stackTrace");
      return null;
    }
  }

  /// Initialize the Opus decoder
  /// Returns true if successful, false otherwise
  bool initializeDecoder() {
    if (_decoderInitialized && _decoder != null) return true;
    if (_libopus == null && !_initialized) {
      // Try to initialize library first
      if (!initialize()) {
        return false;
      }
    }

    try {
      // Get decoder functions
      final opusDecoderGetSize = _libopus!.lookupFunction<
          Int32 Function(Int32),
          int Function(int)>('opus_decoder_get_size');

      final opusDecoderInit = _libopus!.lookupFunction<
          Int32 Function(Pointer<Void>, Uint32, Int32),
          int Function(Pointer<Void>, int, int)>('opus_decoder_init');

      // Allocate decoder
      final decoderSize = opusDecoderGetSize(channels);
      _decoder = malloc<Uint8>(decoderSize).cast<Void>();

      // Initialize decoder
      final initResult = opusDecoderInit(_decoder!, sampleRate, channels);
      if (initResult < 0) {
        print("Opus decoder init failed: $initResult");
        malloc.free(_decoder!);
        _decoder = null;
        return false;
      }

      // Allocate decode buffer (for PCM output)
      _decodeBuffer = malloc<Int16>(frameSize);

      _decoderInitialized = true;
      print("Opus decoder initialized successfully");
      return true;
    } catch (e, stackTrace) {
      print("Error initializing Opus decoder: $e");
      print("Stack trace: $stackTrace");
      return false;
    }
  }

  /// Decode an Opus frame to PCM16
  /// Returns the decoded PCM data, or null on error
  Uint8List? decode(Uint8List opusFrame) {
    if (opusFrame.isEmpty) {
      // Empty frame is valid (end of stream signal)
      return Uint8List(0);
    }

    if (!_decoderInitialized || _decoder == null) {
      if (!initializeDecoder()) {
        return null;
      }
    }

    try {
      // Get decode function
      final opusDecode = _libopus!.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Uint8>, Int32, Pointer<Int16>, Int32, Int32),
          int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Int16>, int, int)>('opus_decode');

      // Allocate memory for Opus packet
      final opusPtr = malloc<Uint8>(opusFrame.length);
      opusPtr.asTypedList(opusFrame.length).setRange(0, opusFrame.length, opusFrame);

      // Decode
      final decodedSamples = opusDecode(
        _decoder!,
        opusPtr,
        opusFrame.length,
        _decodeBuffer!,
        frameSize,
        0, // no FEC
      );

      // Free Opus packet memory
      malloc.free(opusPtr);

      if (decodedSamples < 0) {
        print("Opus decoding failed: $decodedSamples");
        return null;
      }

      // Convert Int16 samples to bytes (little-endian)
      final pcmData = Uint8List(decodedSamples * 2);
      final pcmBytes = pcmData.buffer.asByteData();
      final pcmNative = _decodeBuffer!.asTypedList(decodedSamples);
      for (int i = 0; i < decodedSamples; i++) {
        pcmBytes.setInt16(i * 2, pcmNative[i], Endian.little);
      }

      return pcmData;
    } catch (e, stackTrace) {
      print("Error decoding Opus frame: $e");
      print("Stack trace: $stackTrace");
      return null;
    }
  }

  /// Decode multiple Opus frames to PCM16
  /// Returns combined PCM data
  Uint8List? decodeFrames(List<Uint8List> opusFrames) {
    final List<Uint8List> pcmChunks = [];
    
    for (final frame in opusFrames) {
      final pcm = decode(frame);
      if (pcm != null && pcm.isNotEmpty) {
        pcmChunks.add(pcm);
      }
    }
    
    if (pcmChunks.isEmpty) {
      return null;
    }
    
    // Combine all PCM chunks
    int totalLength = 0;
    for (var chunk in pcmChunks) {
      totalLength += chunk.length;
    }
    
    final combinedPcm = Uint8List(totalLength);
    int offset = 0;
    for (var chunk in pcmChunks) {
      combinedPcm.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    
    return combinedPcm;
  }

  /// Dispose resources
  void dispose() {
    if (_encoder != null) {
      try {
        malloc.free(_encoder!);
        if (_outputBuffer != null) {
          malloc.free(_outputBuffer!);
        }
      } catch (e) {
        print("Error disposing Opus encoder: $e");
      }
      _encoder = null;
      _outputBuffer = null;
    }
    
    if (_decoder != null) {
      try {
        malloc.free(_decoder!);
        if (_decodeBuffer != null) {
          malloc.free(_decodeBuffer!);
        }
      } catch (e) {
        print("Error disposing Opus decoder: $e");
      }
      _decoder = null;
      _decodeBuffer = null;
    }
    
    _initialized = false;
    _decoderInitialized = false;
  }
}

