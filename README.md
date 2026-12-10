# ORClient

An ultra-lightweight OpenRouter chat client for iPhone 6 / iOS 12.5.7 (checkra1n jailbreak).

Pure **Objective-C + UIKit + libsqlite3**. No third-party libraries, no WebView, no Auto Layout, no storyboards. Binary size is ~200-300 KB with a ~10-15 MB memory footprint.

## Project structure

```
ORClient/
├── Makefile                 # Theos application.mk, links -lsqlite3
├── control                  # .deb metadata
├── entitlements.plist       # keychain-access-groups + platform-application
├── build.sh                 # helper: clean / package / install <ip>
├── make_assets.py           # regenerates the icon and launch images without Xcode
├── Resources/
│   ├── Info.plist
│   ├── Icon-60@2x.png / Icon-60@3x.png
│   └── LaunchImage-*.png    # used instead of a launch storyboard (no ibtool on Linux)
└── Sources/
    ├── main.m
    ├── ORAppDelegate.{h,m}          # window + UINavigationController, no scenes
    ├── ORModels.{h,m}               # ORChat, ORMessage (+ row height cache)
    ├── ORStore.{h,m}                # SQLite: schema, pagination, request context
    ├── ORKeychain.{h,m}             # thin Security.framework wrapper
    ├── ORSettings.{h,m}             # API key -> Keychain, everything else -> NSUserDefaults
    ├── OROpenRouterClient.{h,m}     # NSURLSession: plain requests + SSE streaming
    ├── ORMessageCell.{h,m}          # manual layout, cached heights
    ├── ORChatListViewController.{h,m}
    ├── ORChatViewController.{h,m}
    ├── ORModelPickerViewController.{h,m}
    └── ORSettingsViewController.{h,m}
```

Architecture is flat MVC with no DI containers and no reactive frameworks: three singletons (`ORStore`, `ORSettings`, `OROpenRouterClient`) and four view controllers. Anything not on screen does not stay in memory.

## Network layer (`OROpenRouterClient`)

- **Two sessions.** `ephemeralSessionConfiguration` (`URLCache = nil`) so responses never accumulate in RAM or on disk. Plain requests go through a completion-handler session; streaming uses a separate `NSURLSessionDataDelegate` session with a single-threaded queue.
- **`HTTPMaximumConnectionsPerHost = 2`**, 60 s / 300 s timeouts.
- **Byte-level SSE parser.** An `NSMutableData` buffer, `\n` scanning, `strncmp` prefix checks, and JSON parsing only for actual payload lines - no `NSString` allocation per chunk. An incomplete trailing line stays in the buffer until the next chunk arrives.
- **UI coalescing.** Deltas accumulate and the table redraws a single row on a 120 ms timer - on an A8 that is the difference between 60 fps and a slideshow.
- Sends `Authorization: Bearer ...`, `HTTP-Referer`, and `X-Title` headers as OpenRouter requires.
- Errors are unwrapped from `{"error":{"message":...}}` instead of surfacing a bare "HTTP 400".

### API

```objc
- (ORRequestHandle *)sendMessages:(NSArray<NSDictionary *> *)messages
                            model:(NSString *)model
                       completion:(void (^)(NSString *reply, NSError *error))completion;

- (ORRequestHandle *)streamMessages:(NSArray<NSDictionary *> *)messages
                              model:(NSString *)model
                            onDelta:(void (^)(NSString *delta))onDelta
                           onFinish:(void (^)(NSString *fullText, NSError *error))onFinish;

- (void)fetchModelIds:(void (^)(NSArray<NSString *> *ids, NSError *error))completion;
```

`ORRequestHandle` supports cancellation: the Send button turns into Stop and aborts the task.

## Building on Arch Linux

```bash
# 1. Dependencies
sudo pacman -S --needed base-devel git curl perl unzip clang llvm python

# 2. Theos
bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)"
export THEOS=~/theos
echo 'export THEOS=~/theos' >> ~/.bashrc

# 3. SDK (if the installer did not fetch one) - iPhoneOS12.4.sdk from theos/sdks
git clone --depth=1 https://github.com/theos/sdks.git /tmp/sdks
cp -r /tmp/sdks/iPhoneOS12.4.sdk $THEOS/sdks/

# 4. Build
unzip ORClient.zip && cd ORClient
python3 make_assets.py        # optional, PNGs are already in Resources
chmod +x build.sh
./build.sh package            # -> packages/vip.encrize.orclient_1.0.0_iphoneos-arm.deb
```

### Installing on the device

```bash
# over SSH (checkra1n + OpenSSH)
./build.sh install 192.168.1.50

# or manually
scp packages/*.deb root@192.168.1.50:/tmp/
ssh root@192.168.1.50 'dpkg -i /tmp/*.deb && uicache -p /Applications/ORClient.app'
```

The default root password is `alpine`. Filza works too: open the `.deb` and tap Install.

**If the app will not launch** (icon flashes and closes), it is almost always the signature:

```bash
ssh root@<ip>
ldid -S/Applications/ORClient.app/entitlements.plist /Applications/ORClient.app/ORClient
uicache -p /Applications/ORClient.app
```

## Usage

1. Launch **ORClient** and open **Settings**.
2. Paste your OpenRouter key (`sk-or-v1-...`). It goes straight to the Keychain.
3. **Model**: pick from presets or "Recent", tap **Custom** to enter an id manually (`anthropic/claude-3.5-sonnet`), or fetch the full catalog from the server.
4. Optionally tune: system prompt, temperature, max tokens, context depth, streaming on/off.
5. **Test connection** verifies the key with a single request.
6. Go back, then **+** creates a chat. Swipe a row in the list for Rename / Delete.
7. In a chat: tap a message for Copy / Delete. The **Model** button changes the model for that chat. While generating, Send becomes **Stop**.

The database lives at `Documents/orclient.sqlite` inside the app sandbox - the path is shown at the bottom of Settings and can be pulled with Filza.

## Deliberately out of scope

- No Markdown rendering - the main source of lag on an A8. Text is shown as-is.
- No attachments/images, no spend history, no multi-account support.
- No background completion of responses when the app is suspended (needs a background task).
- For full-text history search, add an `FTS5` table; the SQLite bundled with iOS 12 supports it.
