#!/usr/bin/env python3
"""
Simple WebSocket test script for ws://192.168.86.174:8000/xiaozhi/v1/
"""
import asyncio
import websockets
import json
import sys

async def test_websocket():
    url = "ws://192.168.86.174:8000/xiaozhi/v1/"
    
    print(f"Attempting to connect to: {url}")
    
    try:
        async with websockets.connect(url, ping_interval=None) as websocket:
            print("✅ Connected successfully!")
            print("Waiting for messages...")
            
            # Send hello message matching server expectations (from test_page.html)
            hello_message = {
                "type": "hello",
                "device_id": "test-device-123",
                "device_name": "Web测试设备",
                "device_mac": "AA:BB:CC:DD:EE:FF",
                "token": "your-token1",
                "features": {
                    "mcp": True
                }
            }
            
            print(f"\n📤 Sending hello message:")
            print(json.dumps(hello_message, indent=2))
            await websocket.send(json.dumps(hello_message))
            
            # Wait for hello response with session_id
            try:
                response = await asyncio.wait_for(websocket.recv(), timeout=5.0)
                print(f"\n📥 Received response:")
                if isinstance(response, str):
                    try:
                        parsed = json.loads(response)
                        print(json.dumps(parsed, indent=2))
                        if parsed.get("type") == "hello" and parsed.get("session_id"):
                            print(f"\n✅ Server hello received! Session ID: {parsed['session_id']}")
                    except json.JSONDecodeError:
                        print(response)
                else:
                    print(f"Binary data: {len(response)} bytes")
            except asyncio.TimeoutError:
                print("\n⏱️  No response received within 5 seconds")
                print("   (Server may have closed connection or requires different format)")
            
            # Keep connection open for a bit to see if more messages arrive
            print("\nListening for additional messages (press Ctrl+C to exit)...")
            try:
                while True:
                    message = await asyncio.wait_for(websocket.recv(), timeout=2.0)
                    print(f"\n📥 Received: {message}")
            except asyncio.TimeoutError:
                print("\n✅ Connection test completed successfully")
                
    except websockets.exceptions.InvalidURI as e:
        print(f"❌ Invalid URI: {e}")
        sys.exit(1)
    except websockets.exceptions.ConnectionClosed as e:
        print(f"❌ Connection closed: {e}")
        sys.exit(1)
    except ConnectionRefusedError:
        print(f"❌ Connection refused. Is the server running at {url}?")
        sys.exit(1)
    except OSError as e:
        print(f"❌ Network error: {e}")
        print("   Make sure the server is running and accessible")
        sys.exit(1)
    except Exception as e:
        print(f"❌ Error: {type(e).__name__}: {e}")
        sys.exit(1)

if __name__ == "__main__":
    try:
        asyncio.run(test_websocket())
    except KeyboardInterrupt:
        print("\n\n👋 Test interrupted by user")
        sys.exit(0)

