#!/usr/bin/env python3
"""
Simple WebSocket connectivity test - just checks if endpoint is reachable
"""
import asyncio
import websockets
import sys

async def test_connection():
    url = "ws://192.168.86.174:8000/xiaozhi/v1/"
    
    print(f"Testing connection to: {url}")
    
    try:
        async with websockets.connect(url, ping_interval=None) as websocket:
            print("✅ SUCCESS: WebSocket endpoint is reachable and accepting connections!")
            print(f"   Connection state: {websocket.state}")
            return True
    except ConnectionRefusedError:
        print(f"❌ FAILED: Connection refused")
        print("   → Server is not running or not accessible at this address")
        return False
    except OSError as e:
        print(f"❌ FAILED: Network error - {e}")
        print("   → Check if server is running and IP address is correct")
        return False
    except Exception as e:
        print(f"❌ FAILED: {type(e).__name__}: {e}")
        return False

if __name__ == "__main__":
    success = asyncio.run(test_connection())
    sys.exit(0 if success else 1)

