# EazyDesc

EazyDesc describes the pictures you get in Messages, email and Slack. Put your screen reader on a
message or picture, press one shortcut, and Claude describes it. Then ask follow-up questions.

It lives in the Mac menu bar and the Windows system tray, and is worked entirely from the keyboard.

EazyDesc was first released as Limner. Updating from it keeps your Mac permissions, API key and shortcut.

## Shortcut

| | Describe the focused item |
|---|---|
| Mac | **Control+Command+Shift+1** |
| Windows | **Control+Shift+1** |

You can choose another shortcut in Preferences. On a Mac, any shortcut with Control+Option reaches
EazyDesc only with VoiceOver off, because VoiceOver takes those combinations before any app can. That
is why the default is not Control+Option+Command+Shift+1.

## Install

Download the newest version from [Releases](https://github.com/lisan-hasnain-786/eazydesc/releases).

### Mac (macOS 14 or later)

1. Unzip `EazyDesc-…-mac.zip` and move **EazyDesc** to your Applications folder.
2. Open it. The download is not notarised by Apple, so the first time macOS stops it: open
   **System Settings > Privacy & Security** and choose **Open Anyway**.
3. EazyDesc appears in the menu bar. It has no Dock icon.

EazyDesc needs two permissions, and asks for them when it starts with VoiceOver on:

- **Control VoiceOver**: this is how it finds the item under the VoiceOver cursor. Choose **Allow**.
- **Screen & System Audio Recording**: so it can take a picture of that one item. In
  **System Settings > Privacy & Security**, turn on EazyDesc, then quit EazyDesc and open it again.
  EazyDesc records no audio and takes a picture only when you press the shortcut.

VoiceOver also needs **Allow VoiceOver to be controlled with AppleScript**, in VoiceOver Utility
under General.

### Windows (10 or 11, 64-bit)

Unzip `EazyDesc-…-windows-x64.zip` and run `EazyDesc.exe`. It appears in the system tray. Windows may
warn about an unknown publisher: choose **More info**, then **Run anyway**. Choose
**Start with Windows** in Preferences if you want it always running.

## Claude API key

EazyDesc uses Claude (Claude Sonnet 5.5) through your own API key. Make one at
[console.anthropic.com](https://console.anthropic.com), limited to a single workspace. EazyDesc asks for it the first time, or press
**Command+K** (Mac) or **Control+K** (Windows) in a EazyDesc window. It is kept in the Mac keychain,
or encrypted for your Windows account. Use of the key is billed by Anthropic, separately from a
Claude subscription.

## Using it

EazyDesc takes its picture from the item's own window, so it works with VoiceOver's screen curtain
on. On Windows it does the same, to work under a screen curtain or ScreenShade. If a picture still
comes out black, EazyDesc says so and sends nothing.

**On a Mac:** with VoiceOver on, put the VoiceOver cursor on a message or picture and press the
shortcut. There is nothing to select or copy. With VoiceOver off, copy a picture first.

**On Windows:** move the focus to a message or picture and press the shortcut. EazyDesc sends what is
inside the focused item's outline on screen. If your screen reader is only reading with its virtual
cursor, the focus may be on the whole message, and the whole message is described. You can also copy
a picture and press the shortcut when nothing else has the focus.

Your screen reader says "Processing the picture", then reads the description, or says why it failed
or that the picture could not be recognised. The same words are shown at the top of the window.

## Keyboard shortcuts in EazyDesc's windows

| What it does | Mac | Windows |
|---|---|---|
| Ask a follow-up (opens the follow-up window) | Command+R | Control+R |
| Send the question | Return | Enter |
| Go back to the description | Command+D | Control+D |
| Copy the description or answers | Command+Shift+C | Control+Shift+C |
| Try again after a failure | Command+T | Control+T |
| Set the API key | Command+K | Control+K |
| Open Preferences | Command+Comma | Control+Comma |
| Close the window | Escape | Escape |

Tab moves between the question box and the answers. Closing the description window returns you to
the app you came from.

The window shortcuts avoid the keys screen readers use: VoiceOver's Control+Option and Caps Lock,
and NVDA's and JAWS's Insert and Caps Lock.

## Preferences

Open them from the menu bar or tray icon, or press **Command+Comma** (Mac) or **Control+Comma**
(Windows) in a EazyDesc window.

| What it does | Mac | Windows |
|---|---|---|
| Choose the shortcut | Tab to the shortcut box and type the keys | Tab to the shortcut box and type the keys |
| Go back to the default shortcut | Command+D | Control+D |
| Set the API key | Command+K | Control+K |
| Open at login, or start with Windows | Command+L | Control+L |
| Open the Control VoiceOver permission | Command+1 | not needed |
| Open the screen recording permission | Command+2 | not needed |
| Open VoiceOver Utility for AppleScript control | Command+3 | not needed |

A Mac shortcut needs Command plus Control, Option or Shift. A Windows shortcut needs Control and
Shift. EazyDesc shows whether each Mac permission is allowed and opens the right setting. Only you
can change a permission: macOS does not let an app grant its own.

## Privacy

Pressing the shortcut sends a picture of that one item, and the words the screen reader reports for
it, to Anthropic. Nothing is sent at any other time. That picture can include names and message
text, so only use it on things you are happy to send. EazyDesc keeps no history and writes neither
pictures nor descriptions to its logs.

## Limits

- Only the part of the item inside its window is captured. Scroll a picture fully into view first.
- Tested with VoiceOver's screen curtain. Not yet tested with NVDA's screen curtain, JAWS
  ScreenShade or speech from NVDA or JAWS.
- On Mac, items are read through VoiceOver. With another screen reader alone, copy the picture.
- On Windows, **Control+Shift+1** is also an Outlook Quick Step shortcut. While EazyDesc is running,
  the shortcut goes to EazyDesc. Choose another in Preferences if you use Quick Steps.
- On macOS 15 or later, macOS may ask from time to time whether EazyDesc may still see the screen.

## Build from source

Mac, with Xcode's command line tools:

```bash
mac/install.sh
```

Windows, with the .NET 10 SDK:

```powershell
dotnet test windows/EazyDesc.Tests
dotnet publish windows/EazyDesc.App -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o windows/dist
```

Tests never contact Anthropic. Setting `EAZYDESC_API_URL` to an address on your own computer points
the app at a stand-in server with a dummy key.
