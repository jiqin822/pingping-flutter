#!/usr/bin/env python3
"""
Complete WebSocket test script matching test_page.html behavior:
1. First connects to OTA endpoint to get WebSocket URL
2. Then connects to WebSocket with proper query parameters
3. Sends hello message matching server expectations
"""
import asyncio
import websockets
import json
import sys
import aiohttp

async def get_websocket_url_from_ota(ota_url, device_id, client_id, device_mac):
    """Get WebSocket URL from OTA endpoint"""
    print(f"📡 Connecting to OTA endpoint: {ota_url}")
    
    ota_payload = {
        "version": 0,
        "uuid": "",
        "application": {
            "name": "pingping-web-test",
            "version": "1.0.0",
            "compile_time": "2025-04-16 10:00:00",
            "idf_version": "4.4.3",
            "elf_sha256": "1234567890abcdef1234567890abcdef1234567890abcdef"
        },
        "ota": {"label": "pingping-web-test"},
        "board": {
            "type": "pingping-web-test",
            "ssid": "pingping-web-test",
            "rssi": 0,
            "channel": 0,
            "ip": "192.168.1.1",
            "mac": device_mac
        },
        "flash_size": 0,
        "minimum_free_heap_size": 0,
        "mac_address": device_mac,
        "chip_model_name": "",
        "chip_info": {"model": 0, "cores": 0, "revision": 0, "features": 0},
        "partition_table": [{"label": "", "type": 0, "subtype": 0, "address": 0, "size": 0}]
    }
    
    headers = {
        "Content-Type": "application/json",
        "Device-Id": device_id,
        "Client-Id": client_id
    }
    
    try:
        async with aiohttp.ClientSession() as session:
            async with session.post(ota_url, json=ota_payload, headers=headers) as response:
                if not response.ok:
                    print(f"❌ OTA request failed: {response.status} {response.reason}")
                    return None
                
                result = await response.json()
                print(f"✅ OTA response received")
                
                if "websocket" in result and "url" in result["websocket"]:
                    ws_info = result["websocket"]
                    return {
                        "url": ws_info["url"],
                        "token": ws_info.get("token", "")
                    }
                else:
                    print("❌ OTA response missing websocket information")
                    return None
    except Exception as e:
        print(f"❌ OTA request error: {e}")
        return None

async def test_websocket_with_ota(ota_url, device_id, client_id, device_mac, device_name, token):
    """Test WebSocket connection using OTA flow"""
    
    # Step 1: Get WebSocket URL from OTA
    ws_info = await get_websocket_url_from_ota(ota_url, device_id, client_id, device_mac)
    if not ws_info:
        print("\n⚠️  Falling back to direct WebSocket connection...")
        ws_url = "ws://192.168.86.174:8000/xiaozhi/v1/"
        ws_token = token
    else:
        ws_url = ws_info["url"]
        ws_token = ws_info.get("token") or token
        print(f"\n✅ Got WebSocket URL from OTA: {ws_url}")
    
    # Step 2: Build WebSocket URL with query parameters
    from urllib.parse import urlparse, urlunparse, parse_qs, urlencode
    
    parsed = urlparse(ws_url)
    query_params = parse_qs(parsed.query)
    
    # Add authorization token
    if ws_token:
        if not ws_token.startswith("Bearer "):
            query_params["authorization"] = [f"Bearer {ws_token}"]
        else:
            query_params["authorization"] = [ws_token]
    
    # Add device-id and client-id
    query_params["device-id"] = [device_id]
    query_params["client-id"] = [client_id]
    
    # Rebuild URL
    new_query = urlencode(query_params, doseq=True)
    final_url = urlunparse((
        parsed.scheme,
        parsed.netloc,
        parsed.path,
        parsed.params,
        new_query,
        parsed.fragment
    ))
    
    print(f"\n🔌 Connecting to WebSocket: {final_url}")
    
    # Step 3: Connect to WebSocket
    try:
        async with websockets.connect(final_url, ping_interval=None) as websocket:
            print("✅ WebSocket connected successfully!")
            
            # Step 4: Send hello message (matching test_page.html format)
            hello_message = {
                "type": "hello",
                "device_id": device_id,
                "device_name": device_name,
                "device_mac": device_mac,
                "token": token,
                "features": {
                    "mcp": True
                }
            }
            
            print(f"\n📤 Sending hello message:")
            print(json.dumps(hello_message, indent=2, ensure_ascii=False))
            await websocket.send(json.dumps(hello_message))
            
            # Step 5: Wait for server hello response
            try:
                response = await asyncio.wait_for(websocket.recv(), timeout=5.0)
                print(f"\n📥 Received response:")
                if isinstance(response, str):
                    try:
                        parsed = json.loads(response)
                        print(json.dumps(parsed, indent=2, ensure_ascii=False))
                        if parsed.get("type") == "hello" and parsed.get("session_id"):
                            print(f"\n✅ Server hello received! Session ID: {parsed['session_id']}")
                            return True
                    except json.JSONDecodeError:
                        print(response)
                else:
                    print(f"Binary data: {len(response)} bytes")
            except asyncio.TimeoutError:
                print("\n⏱️  No response received within 5 seconds")
                return False
            
            # Keep connection open briefly
            print("\n✅ Connection test completed successfully")
            return True
            
    except Exception as e:
        print(f"❌ WebSocket error: {type(e).__name__}: {e}")
        return False

async def test_direct_websocket(url, device_id, device_name, device_mac, token):
    """Test WebSocket connection directly (without OTA)"""
    print(f"\n🔌 Testing direct WebSocket connection: {url}")
    
    try:
        async with websockets.connect(url, ping_interval=None) as websocket:
            print("✅ Connected successfully!")
            
            hello_message = {
                "type": "hello",
                "device_id": device_id,
                "device_name": device_name,
                "device_mac": device_mac,
                "token": token,
                "features": {
                    "mcp": True
                }
            }
            
            print(f"\n📤 Sending hello message:")
            print(json.dumps(hello_message, indent=2, ensure_ascii=False))
            await websocket.send(json.dumps(hello_message))
            
            try:
                response = await asyncio.wait_for(websocket.recv(), timeout=5.0)
                print(f"\n📥 Received response:")
                if isinstance(response, str):
                    try:
                        parsed = json.loads(response)
                        print(json.dumps(parsed, indent=2, ensure_ascii=False))
                        if parsed.get("type") == "hello" and parsed.get("session_id"):
                            print(f"\n✅ Server hello received! Session ID: {parsed['session_id']}")
                            return True
                    except json.JSONDecodeError:
                        print(response)
                else:
                    print(f"Binary data: {len(response)} bytes")
            except asyncio.TimeoutError:
                print("\n⏱️  No response received within 5 seconds")
                return False
            
            return True
            
    except Exception as e:
        print(f"❌ Error: {type(e).__name__}: {e}")
        return False

if __name__ == "__main__":
    # Configuration (matching test_page.html defaults)
    OTA_URL = "http://127.0.0.1:8002/pingping/ota/"
    WS_URL = "ws://192.168.86.174:8000/xiaozhi/v1/"
    DEVICE_ID = "test-device-123"
    CLIENT_ID = "web_test_client"
    DEVICE_MAC = "AA:BB:CC:DD:EE:FF"
    DEVICE_NAME = "Web测试设备"
    TOKEN = "your-token1"
    
    print("=" * 60)
    print("WebSocket Test Script (matching test_page.html protocol)")
    print("=" * 60)
    
    # Allow command line arguments
    if len(sys.argv) > 1:
        if sys.argv[1] == "--direct":
            # Direct connection test
            success = asyncio.run(test_direct_websocket(
                WS_URL, DEVICE_ID, DEVICE_NAME, DEVICE_MAC, TOKEN
            ))
        elif sys.argv[1] == "--ota":
            # OTA-based connection test
            success = asyncio.run(test_websocket_with_ota(
                OTA_URL, DEVICE_ID, CLIENT_ID, DEVICE_MAC, DEVICE_NAME, TOKEN
            ))
        else:
            print(f"Unknown option: {sys.argv[1]}")
            print("Usage: python3 test_websocket_with_ota.py [--direct|--ota]")
            sys.exit(1)
    else:
        # Try direct connection first (simpler)
        print("\n[Mode: Direct Connection]")
        success = asyncio.run(test_direct_websocket(
            WS_URL, DEVICE_ID, DEVICE_NAME, DEVICE_MAC, TOKEN
        ))
        
        if not success:
            print("\n" + "=" * 60)
            print("[Mode: OTA-based Connection]")
            print("=" * 60)
            success = asyncio.run(test_websocket_with_ota(
                OTA_URL, DEVICE_ID, CLIENT_ID, DEVICE_MAC, DEVICE_NAME, TOKEN
            ))
    
    sys.exit(0 if success else 1)

