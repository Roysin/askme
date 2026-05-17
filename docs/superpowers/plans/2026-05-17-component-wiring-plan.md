# Component Wiring & Final Assembly Plan

> **Status:** All source code is already written. Components (WeatherCard, ActionCard, DataCard, TaskList, ProgressTracker), tool schemas, content parser with JSON extraction, MessageBubble rendering — all done. What remains: build verification, test, and package.

**Goal:** Verify the end-to-end "JSON in markdown" interactive component flow works with OpenClaw, then build and package.

**Current State:** The AIService sends a system prompt with JSON examples, includes tool schemas in the request, the response parser handles both `tool_calls` and inline JSON, the ContentParser extracts `{"component":"WeatherCard"...}` patterns from text, and MessageBubble renders them as SwiftUI views.

---

### Task 1: Build & Verify

- [ ] **Step 1: Build Release**

```bash
cd /Users/baolisongshu/Developer/askme
xcodebuild -project askme.xcodeproj -scheme askme \
  -configuration Release CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 2: Run and test with OpenClaw**

Send a query like "苏州明天天气怎么样" to verify:
- AI responds with `{"component":"WeatherCard",...}` as plain text
- ContentParser extracts the JSON
- WeatherCardView renders

- [ ] **Step 3: Commit**

### Task 2: Build DMG

- [ ] **Step 1: Clean and build Release**

```bash
cd /Users/baolisongshu/Developer/askme
rm -f ~/Desktop/askme.dmg
xcodebuild -project askme.xcodeproj -scheme askme \
  -configuration Release CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
```

- [ ] **Step 2: Create DMG**

```bash
APP_PATH=$(find ~/Library/Developer/Xcode/DerivedData/askme-*/Build/Products/Release \
  -name "askme.app" -type d 2>/dev/null | head -1)
TMP_DIR=$(mktemp -d)
DMG_SRC="$TMP_DIR/dmg_src"
mkdir -p "$DMG_SRC"
cp -R "$APP_PATH" "$DMG_SRC/"
ln -s /Applications "$DMG_SRC/Applications"
hdiutil create -volname "askme" -srcfolder "$DMG_SRC" -ov \
  -format UDZO -imagekey zlib-level=9 "$HOME/Desktop/askme.dmg"
rm -rf "$TMP_DIR"
```
Expected: `~/Desktop/askme.dmg` created (~1.6MB)
