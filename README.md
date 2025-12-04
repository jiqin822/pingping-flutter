# PingPing Flutter - Cross-Platform AI Voice Chatbot

A cross-platform Flutter version of the PingPing AI voice chatbot app. This app works on iOS, Android, and can be extended to web and desktop platforms.

> **Note**: For the native iOS (Swift/SwiftUI) version, see the [pingping-ios](../pingping-ios/) directory.

## Features

- 🎤 Voice interaction with streaming ASR + LLM + TTS
- 🔊 Real-time audio recording and playback
- 🌐 WebSocket communication protocol
- 🎨 Beautiful UI with emoji display
- 🌍 Multi-language support (Chinese, English, Japanese)
- 📱 Native experience on iOS and Android
- 🔌 MCP protocol support for device control
- 🚀 Cross-platform compatibility

## Requirements

- Flutter SDK 3.0.0 or later
- Dart 3.0.0 or later
- iOS 12.0+ (for iOS builds)
- Android API 21+ (for Android builds)

## Installation

### 1. Install Flutter

If you haven't already, install Flutter by following the [official Flutter installation guide](https://docs.flutter.dev/get-started/install).

### 2. Get Dependencies

```bash
flutter pub get
```

### 3. Run the App

**For iOS:**
```bash
flutter run -d ios
```

**For Android:**
```bash
flutter run -d android
```

**For a specific device:**
```bash
flutter devices  # List available devices
flutter run -d <device-id>
```

## Project Structure

```
lib/
├── main.dart                 # App entry point
├── screens/
│   ├── home_screen.dart      # Main UI with voice interaction
│   └── settings_screen.dart  # Settings and configuration
└── services/
    ├── application.dart       # Main app state management
    ├── audio_service.dart     # Audio recording and playback
    ├── websocket_protocol.dart # WebSocket communication
    └── mcp_protocol.dart      # MCP protocol implementation
```

## Configuration

1. Launch the app
2. Tap the settings icon (gear) in the top right
3. Configure:
   - **Server URL**: Default is `wss://xiaozhi.me/ws`
   - **Auth Token**: Optional authentication token
   - **Language**: Choose your preferred language

## Platform-Specific Setup

### iOS

1. Open `ios/Runner.xcworkspace` in Xcode
2. Select your development team in Signing & Capabilities
3. Build and run

**Permissions:**
- Microphone permission is automatically requested on first use
- The permission description is configured in `ios/Runner/Info.plist`

### Android

1. Open `android/` in Android Studio
2. Sync Gradle files
3. Build and run

**Permissions:**
- Microphone permission is automatically requested on first use
- Permissions are configured in `android/app/src/main/AndroidManifest.xml`

## Testing

### Quick Test

1. Build and run the app
2. Check connection status (green dot = connected)
3. Tap the microphone button to start recording
4. Speak into the microphone
5. Watch for state changes (emoji updates)
6. Listen for audio response

### Testing Checklist

- [ ] App launches without crashes
- [ ] WebSocket connects to server
- [ ] Microphone permission is requested
- [ ] Recording starts/stops correctly
- [ ] Audio playback works
- [ ] Settings save and reconnect
- [ ] State transitions work correctly
- [ ] Error handling works

## Development

### Key Dependencies

- **provider**: State management
- **flutter_sound**: Audio recording
- **just_audio**: Audio playback
- **web_socket_channel**: WebSocket communication
- **shared_preferences**: Local storage
- **permission_handler**: Permission management
- **device_info_plus**: Device information
- **battery_plus**: Battery status

### Building for Release

**iOS:**
```bash
flutter build ios --release
```

**Android:**
```bash
flutter build apk --release
# or for app bundle:
flutter build appbundle --release
```

## Troubleshooting

### Microphone Permission Issues

**iOS:**
- Go to Settings > Privacy & Security > Microphone
- Enable PingPing

**Android:**
- Go to Settings > Apps > PingPing > Permissions
- Enable Microphone

### Connection Issues

- Verify the server URL is correct
- Check your internet connection
- Ensure the server supports WebSocket connections
- Check firewall settings

### Audio Issues

- Check device volume
- Ensure microphone is not muted
- Try restarting the app
- Check platform-specific audio settings

### Build Issues

**iOS:**
- Run `pod install` in the `ios/` directory
- Clean build: `flutter clean && flutter pub get`

**Android:**
- Run `flutter clean && flutter pub get`
- Invalidate caches in Android Studio

## Differences from iOS Version

The Flutter version maintains the same functionality as the iOS version but with some implementation differences:

1. **Audio Streaming**: Uses `flutter_sound` instead of `AVFoundation`
2. **State Management**: Uses `provider` instead of `Combine`
3. **UI Framework**: Uses Flutter widgets instead of SwiftUI
4. **Platform Channels**: May be needed for advanced platform-specific features

## Future Enhancements

- [ ] Web support
- [ ] Desktop support (Windows, macOS, Linux)
- [ ] Opus audio codec support
- [ ] Better error handling and retry logic
- [ ] Offline mode
- [ ] Push notifications
- [ ] Wake word detection
- [ ] Background audio support

## License

Same as the original iOS project.

