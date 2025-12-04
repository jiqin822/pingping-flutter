# Migration Guide: iOS to Flutter

This guide explains the key differences between the iOS (Swift) and Flutter (Dart) implementations of PingPing.

## Architecture Changes

### State Management
- **iOS**: Uses `Combine` framework with `@Published` properties and `ObservableObject`
- **Flutter**: Uses `provider` package with `ChangeNotifier`

### UI Framework
- **iOS**: SwiftUI with declarative views
- **Flutter**: Flutter widgets with declarative UI (similar approach)

### Audio Handling
- **iOS**: `AVFoundation` with `AVAudioEngine` for real-time streaming
- **Flutter**: `flutter_sound` for recording, `just_audio` for playback
  - Note: Real-time audio streaming in Flutter may require platform channels for optimal performance

### WebSocket
- **iOS**: `URLSessionWebSocketTask`
- **Flutter**: `web_socket_channel` package

### Local Storage
- **iOS**: `UserDefaults`
- **Flutter**: `shared_preferences` package

## Code Mapping

| iOS File | Flutter File | Notes |
|----------|-------------|-------|
| `PingPingApp.swift` | `lib/main.dart` | App entry point |
| `ContentView.swift` | `lib/screens/home_screen.dart` | Main UI |
| `SettingsView.swift` | `lib/screens/settings_screen.dart` | Settings UI |
| `Application.swift` | `lib/services/application.dart` | State management |
| `AudioService.swift` | `lib/services/audio_service.dart` | Audio handling |
| `WebSocketProtocol.swift` | `lib/services/websocket_protocol.dart` | WebSocket communication |
| `MCPProtocol.swift` | `lib/services/mcp_protocol.dart` | MCP protocol |

## Key Implementation Differences

### 1. Audio Streaming

**iOS (Real-time):**
```swift
input.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
    // Direct callback with audio data
    completion(audioData)
}
```

**Flutter (File-based with polling):**
```dart
// Records to file, then reads chunks periodically
// For production, consider platform channels for real-time streaming
_audioChunkTimer = Timer.periodic(Duration(milliseconds: 100), (timer) {
    // Read from file
});
```

**Note**: The Flutter implementation uses a file-based approach with periodic reading. For production use, consider:
- Using platform channels for native audio streaming
- Using a different audio library that supports real-time streaming
- Implementing custom native code for each platform

### 2. State Management

**iOS:**
```swift
@Published var deviceState: DeviceState = .unknown
protocolService.$isConnected
    .assign(to: &$isConnected)
```

**Flutter:**
```dart
DeviceState _deviceState = DeviceState.unknown;
void _setupBindings() {
    _protocolService.addConnectionListener((connected) {
        _isConnected = connected;
        notifyListeners();
    });
}
```

### 3. Device Information

**iOS:**
```swift
UIDevice.current.identifierForVendor?.uuidString
```

**Flutter:**
```dart
final deviceInfo = DeviceInfoPlugin();
final iosInfo = await deviceInfo.iosInfo;
iosInfo.identifierForVendor
```

### 4. Permissions

**iOS:**
- Handled via `Info.plist` and runtime requests

**Flutter:**
- Uses `permission_handler` package
- Platform-specific configuration in `Info.plist` (iOS) and `AndroidManifest.xml` (Android)

## Platform-Specific Considerations

### iOS
- Permissions configured in `ios/Runner/Info.plist`
- Code signing required for device deployment
- Uses same underlying iOS APIs through Flutter plugins

### Android
- Permissions configured in `android/app/src/main/AndroidManifest.xml`
- Requires API level 21+
- May need additional configuration for audio recording

## Performance Considerations

1. **Audio Streaming**: The current Flutter implementation uses file-based recording with periodic reads. For production:
   - Consider platform channels for native audio streaming
   - Optimize buffer sizes and read intervals
   - Test on both iOS and Android for performance differences

2. **WebSocket**: The Flutter implementation should perform similarly to iOS, but test on both platforms.

3. **UI Performance**: Flutter's rendering engine should provide smooth animations similar to native iOS.

## Testing Differences

- **iOS**: Test on iOS simulators and devices
- **Flutter**: Test on both iOS and Android simulators/devices
- Use `flutter test` for unit tests
- Use `flutter drive` for integration tests

## Next Steps

1. **Test the Flutter app** on both iOS and Android
2. **Optimize audio streaming** if real-time performance is critical
3. **Add platform-specific features** using platform channels if needed
4. **Consider web/desktop support** - Flutter makes this easier than native iOS

## Known Limitations

1. Audio streaming is file-based rather than real-time (may need optimization)
2. Some iOS-specific features may require platform channels
3. Battery level detection works on both platforms via `battery_plus`
4. LED control is not available on most mobile devices (as in iOS version)

## Resources

- [Flutter Documentation](https://docs.flutter.dev/)
- [Flutter Sound Package](https://pub.dev/packages/flutter_sound)
- [Provider Package](https://pub.dev/packages/provider)
- [Platform Channels Guide](https://docs.flutter.dev/platform-integration/platform-channels)

