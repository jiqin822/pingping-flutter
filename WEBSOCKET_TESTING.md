# WebSocket Testing Guide

This document explains how to test the WebSocket connection matching the server's expected protocol (based on `test_page.html`).

## Server Protocol

Based on the test page implementation, the server expects:

### 1. Connection Flow

**Option A: Direct Connection (Simpler)**
- Connect directly to: `ws://192.168.86.174:8000/xiaozhi/v1/`
- Query parameters:
  - `authorization`: Bearer token (if available)
  - `device-id`: Device identifier
  - `client-id`: Client identifier

**Option B: OTA-based Connection (Recommended)**
- First, POST to OTA endpoint: `http://127.0.0.1:8002/pingping/ota/`
- OTA returns WebSocket URL and token
- Connect to returned WebSocket URL with query parameters

### 2. Hello Message Format

The server expects this hello message format:

```json
{
  "type": "hello",
  "device_id": "device-identifier",
  "device_name": "Device Name",
  "device_mac": "AA:BB:CC:DD:EE:FF",
  "token": "your-token",
  "features": {
    "mcp": true
  }
}
```

**Key differences from previous format:**
- ❌ Removed: `version`, `transport`, `client_id`, `audio_params`
- ✅ Added: `device_name`, `device_mac`, `token` (in message body)

### 3. Server Response

The server should respond with:

```json
{
  "type": "hello",
  "session_id": "session-id-here"
}
```

## Test Scripts

### 1. Simple Direct Test

```bash
python3 test_websocket.py
```

Tests direct WebSocket connection with correct hello message format.

### 2. Complete OTA-based Test

```bash
python3 test_websocket_with_ota.py --ota
```

Tests full OTA flow (recommended for production).

### 3. Direct Connection Test

```bash
python3 test_websocket_with_ota.py --direct
```

Tests direct connection with proper query parameters.

### 4. Dart/Flutter Test

```bash
dart run test_websocket.dart
```

Tests using Dart (matches Flutter app behavior).

## Flutter App Updates

The Flutter WebSocket protocol has been updated to match server expectations:

1. **Query Parameters**: Now includes `authorization`, `device-id`, `client-id`
2. **Hello Message**: Includes `device_name`, `device_mac`, `token`
3. **Response Handling**: Properly handles `session_id` from server hello

## Configuration

Update these settings in your Flutter app (via Settings screen):

- **Server URL**: `ws://192.168.86.174:8000/xiaozhi/v1/`
- **Device Name**: Your device name (default: "Flutter Device")
- **Device MAC**: MAC address (default: "AA:BB:CC:DD:EE:FF")
- **Auth Token**: Your authentication token

## Troubleshooting

### Server Response: "Port is normal, please use test_page.html to test connection"

This indicates the server is running but may require:
- OTA flow instead of direct connection
- Specific authentication/authorization
- Different endpoint path

### Connection Closes Immediately

- Check hello message format matches exactly
- Verify query parameters are correct
- Ensure token is valid (if required)

### No Response from Server

- Verify server is running and accessible
- Check network connectivity
- Try OTA-based connection flow

## Next Steps

1. Test with OTA endpoint if direct connection doesn't work
2. Verify authentication token is correct
3. Check server logs for detailed error messages
4. Compare with working `test_page.html` connection

