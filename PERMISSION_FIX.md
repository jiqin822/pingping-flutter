# Fixing Microphone Permission on iOS

## The Problem
The app doesn't appear in Settings > Privacy & Security > Microphone because iOS only shows apps there **after** they've requested the permission at least once.

## Solution Steps

### Step 1: Delete the App Completely
1. Long-press the PingPing AI app icon on your iPhone
2. Tap "Remove App"
3. Tap "Delete App" (this removes all data)
4. Confirm deletion

### Step 2: Rebuild and Reinstall
```bash
flutter clean
flutter pub get
flutter run -d 00008120-00123D8E1198C01E
```

### Step 3: Trigger Permission Request
When the app launches:
1. **Wait a few seconds** - the app will automatically try to request permission
2. **OR** tap the microphone button - this will trigger the permission dialog
3. **OR** tap "Request Permission" button if it appears

### Step 4: Grant Permission
- When the iOS permission dialog appears, tap **"Allow"**
- The app will now appear in Settings > Privacy & Security > Microphone

## Why This Happens

iOS requires:
1. `NSMicrophoneUsageDescription` in Info.plist ✅ (we have this)
2. The app must actually **request** permission through native APIs
3. The permission dialog must appear at least once

If the app was installed before the Info.plist was updated, or if permission was never requested, it won't appear in Settings.

## Verification

After following the steps above:
1. Open Settings app
2. Go to Privacy & Security > Microphone
3. You should see "PingPing AI" in the list
4. Toggle it ON if needed

## Alternative: Manual Test

If the above doesn't work, try this in the app:
1. Tap the microphone button
2. This should trigger the permission dialog
3. Even if you tap "Don't Allow", the app will now appear in Settings
4. Then go to Settings and enable it manually

