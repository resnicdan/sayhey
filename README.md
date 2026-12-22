# SayHey

Say a phrase, and your Mac opens an app, opens a link, or presses a keyboard shortcut for you. On-device, sandboxed, no network permission.

Skydive is incredible. You drive it mostly with your voice, but you still have to reach for a keyboard shortcut to start it, which is a little silly. SayHey fixes the silly part. It sits in the menu bar, listens on your Mac for "Hey Skydive", or any phrase you pick, and opens Skydive for you. It does not send your audio anywhere and does not record anything.

I built it for myself. I did not want an always-on listener from a third party that I could not inspect. Siri on my Mac kept getting answered by my iPhone instead. And Voice Control comes with a pile of always-on built-in commands I did not want. So this is the smallest thing that does the one job, and the code is short enough to read in one sitting.

## Install

There is no ready-made download yet, so for now you build it yourself. You need macOS 14 or later and Xcode 16 or later, which is free on the Mac App Store. Then paste this into Terminal:

```sh
git clone https://github.com/resnicdan/sayhey.git
cd sayhey
./build.sh --install
open ~/Applications/SayHey.app
```

That builds SayHey, puts it in the Applications folder inside your home folder, and opens it. The build prints a note about ad-hoc signing. You can ignore it unless you plan to rebuild often (see [Building and testing](#building-and-testing)).

To use the built-in "Hey Skydive" phrase you also need Skydive itself, which comes with ChatGPT for Mac and needs macOS 26 or later.

## First run

SayHey opens a Welcome window the first time. Click Allow on its two rows:

1. **Microphone**, to hear your wake phrase.
2. **Speech Recognition**, to turn what it hears into text, on this Mac.

That is all "Hey Skydive" needs. When it is ready, the menu bar icon is a speech bubble with three sound bars and the menu says "Listening on" followed by the mic's name. macOS shows its orange microphone indicator the whole time SayHey is listening.

You can reopen the Welcome window any time from the menu bar, under "Finish Setup…" until setup is done and "Welcome & Permissions…" afterwards. You can also turn on Start at Login there.

## What it does

- Listens for your wake phrases. Each phrase opens an app, opens a link, or presses a keyboard shortcut.
- Ships with one phrase, "Hey Skydive", which opens Skydive, the same as clicking its Dock icon. One honest difference: Skydive's own shortcut toggles it open and closed; SayHey only opens it.
- Lets you change that phrase or add your own, for any app, link or shortcut.
- Shows a check mark in its menu bar speech bubble when a phrase fires, and the last few words it heard for up to 30 seconds, so you can see what it caught.

Out of the box it needs only two permissions: the microphone and speech recognition. Pressing shortcuts is optional and needs a third (see below).

## Privacy, and how to check it yourself

- SayHey has no network permission. macOS's App Sandbox blocks it from opening any network connection, and the code contains no networking. You can check: `codesign -d --entitlements - /path/to/SayHey.app`.
- SayHey asks macOS for on-device speech recognition only, and won't start if your Mac can't do it on-device. It checks again before every recognition pass. Recognition is done by Apple's built-in speech engine on your Mac.
- SayHey never saves audio or transcripts. The most recent snippet it heard is kept in memory for up to 30 seconds, shown under "Last heard" so you can tune your phrase.
- When it hears your phrase, SayHey opens the app or link, or presses the shortcut you chose. If key presses aren't allowed yet, it opens its own Welcome window instead. It does nothing else to your Mac.
- If the link is a web address, your browser loads it; SayHey itself still makes no network connection.
- The only things SayHey saves are its settings: your phrases, the app, link or shortcut paired with each, and a few on/off switches.
- It writes short status lines to the macOS system log, such as whether it is listening. Mic names and phrases in those lines are marked private, and it never logs what it heard.
- macOS's standard Speech Recognition prompt uses Apple's generic wording, the same for every app, so it does not mention that SayHey asks for on-device recognition only.
- The optional key-press permission lets it send the shortcut you configured; it does not read what you type in other apps. SayHey never asks for it unless you have a trigger that presses a shortcut.

Check the sandbox and the missing network entitlement on your installed copy:

```sh
codesign -d --entitlements - ~/Applications/SayHey.app
```

You should see exactly two entries: `com.apple.security.app-sandbox` and `com.apple.security.device.audio-input`. You should not see `com.apple.security.network.client` or `com.apple.security.network.server`.

Check the on-device setting in the source:

```sh
grep -n requiresOnDeviceRecognition Sources/TriggerApp/Listener.swift
```

## Add your own phrase

Open **Settings…** from the menu bar icon, then **Add Trigger**.

- **Phrase**: what you will say. Two or more words work best; single short words fire by accident, and SayHey warns you.
- **Action**: **Open app** (the default), **Press shortcut** or **Open link**.
  - **Open app**: pick the app from the list. The list shows the apps that are running now, so if you don't see yours, open it first. If the app you picked is no longer on your Mac, the trigger says so instead of firing.
  - **Press shortcut**: click Record Shortcut, then press the shortcut. It needs a modifier key (⌃ ⌥ ⇧ ⌘) or a function key on its own. This needs the optional key-press permission below.
  - **Open link**: paste a link. See [Opening a link](#opening-a-link) below.
- **Also accept**: other spellings, separated by commas. If your phrase gets misheard, copy what "Last heard" shows into this field.

A leading "Hey" also matches "Hi" and "Hay", and spacing inside the phrase does not matter, so "Hey Skydive" also matches "hey sky dive". Each trigger has an on/off switch. Phrase, spelling and link changes apply when you press Return or leave the field; actions and switches apply right away.

SayHey won't use a phrase that is only "Hey", has fewer than three letters, matches another trigger, or is the start of another trigger's phrase (like "Hey Sky" and "Hey Skyline"), because the shorter one would fire before you finish the longer one. It tells you which one to change.

### Opening a link

Paste any link. SayHey hands it to macOS, which opens it in whichever app handles it, so it needs no extra permission. For example:

- A web page: `https://meet.new` starts a Google Meet.
- An Apple Shortcut: `shortcuts://run-shortcut?name=Morning` runs the Shortcut named Morning.
- A Slack channel: `slack://channel?team=T…&id=C…`.

For the Slack link you need two codes. The channel code starts with C: in Slack, right-click the channel, choose Copy → Copy link, and it is the last part of that link. The workspace code starts with T: open Slack in a web browser and it is in the address bar, as `app.slack.com/client/T…/C…`. The link Slack copies also works as-is, but it goes through a browser tab first.

Two limits: a link can only do what the target app has built a link for, and links to files are not supported.

For ready-made links to copy, see [EXAMPLES.md](EXAMPLES.md).

## Optional: pressing shortcuts

A trigger that presses a keyboard shortcut needs a third permission. SayHey only shows it, and only asks for it, once you have a trigger that presses a shortcut. Triggers that open an app or a link never need it.

On macOS 27:

1. Add a phrase with the **Press shortcut** action. SayHey opens its Welcome window with a **Press Keys** row.
2. Click **Allow…** in that row (after the first time it reads **Open Settings…**). macOS either shows its warning straight away or opens System Settings at System & App Protection Override.
3. If System Settings opened, click the **+** below the list and choose SayHey under **Recently Requested**.
4. macOS shows a warning titled "Your Mac will not be able to protect your data from "SayHey"" with five items. Click **OK** on each, then **Allow System & App Protection Override**.
5. Click **Relaunch SayHey** in the Welcome window. macOS applies the permission only after the app restarts.

On earlier versions of macOS, steps 2 to 4 are simpler: turn on SayHey in System Settings under Privacy & Security → Accessibility. Then relaunch as in step 5.

That warning is macOS's standard one for any app allowed to press keys in other apps. It describes everything such an app could in theory reach, not what SayHey does. SayHey presses only the shortcut you configured, and it has no network access. If that screen is more than you want to grant, use **Open app** or **Open link** instead, which need nothing extra.

## Limitations

- English (US) only, for now.
- Uses the built-in mic or a wired or USB mic, never a Bluetooth headset mic. With the lid closed it skips the built-in mic.
- The orange microphone indicator stays on while it listens.
- Needs two permissions. Triggers that press a shortcut need a third, which macOS warns about broadly, and a relaunch after granting it.
- Opening an app only opens it. If the app toggles itself with its own shortcut, saying the phrase again will not close it.
- macOS 14 or later.
- It can occasionally mishear. "Last heard" and "Also accept" are the tuning tools.
- Build from source only, for now.

## FAQ

**Is it always listening?**
Yes, while "Listen for Wake Phrases" is checked in its menu. Uncheck it to pause, and the mic is released; the bars in the menu bar bubble turn into dots. It also stops while your Mac sleeps and picks back up when it wakes. What it hears goes to on-device recognition in memory, is checked against your phrases, and is discarded.

**Why not Siri or Voice Control?**
I tried both. On my Mac, "Hey Siri" was often answered by my iPhone instead. Voice Control works, but it turns on a large set of built-in commands that are always listening too, and I wanted exactly one phrase per action and nothing else.

**Does it work with other apps?**
Yes. A trigger can open any app on your Mac, or any link, with no extra permission. Or it can press any shortcut you record, the same as if you pressed it yourself: app-wide launchers like Spotlight or Raycast respond from anywhere, and shortcuts that only work inside one app go to whichever app is in front. To run something from the Shortcuts app, the simplest route is a `shortcuts://` link (see [Opening a link](#opening-a-link)), which needs no extra permission. You can also give any Shortcut a keyboard shortcut for SayHey to press; that route uses the key-press permission. Either way, SayHey becomes a voice trigger for almost anything.

**Why does pressing shortcuts need a scary-looking permission?**
macOS has a single switch for letting an app press keys in other apps, so its warning covers everything that switch could allow. SayHey only presses the shortcuts you record, and it never asks for this unless you add a trigger that presses a shortcut.

**Why no Bluetooth mics?**
When an app holds a Bluetooth headset's mic open, macOS switches the headset to a call mode and your audio drops to phone-call quality. An always-on listener would do that all day. So SayHey uses the built-in, USB or wired mic, and leaves your headphones alone.

**Isn't this HeyDot?**
HeyDot is a nice open-source project that starts a ChatGPT dot call by voice. SayHey is more general: any phrase, any app, link or shortcut, and it runs sandboxed with no network permission.

**What happens when Skydive gets its own wake word?**
Then use that. SayHey will still be useful for every other app, link and shortcut you have.

**It keeps losing its permissions after I rebuild.**
That is ad-hoc signing, the default. Set `SIGN_IDENTITY` to your own signing identity (see Building and testing) and macOS will remember them.

## Building and testing

```sh
swift test             # unit tests for matching, actions, mic choice and settings storage
./build.sh             # builds build/SayHey.app, signed ad-hoc unless SIGN_IDENTITY is set
./build.sh --install   # also quits the running copy and installs to ~/Applications
```

The code is in two parts. `Sources/TriggerCore` is plain logic with tests: phrase matching, actions and shortcuts, which mic to use, and saved settings. `Sources/TriggerApp` is the menu bar app: listening, permissions, the windows, opening apps and pressing keys. To rename the app, change `APP_NAME` and `BUNDLE_ID` at the top of `build.sh`.

### Keeping permissions when you rebuild

`build.sh` signs the app ad-hoc by default and warns you. That is fine if you install once. But with ad-hoc signing, macOS forgets SayHey's permissions every time you rebuild. To keep them, sign with your own identity by setting `SIGN_IDENTITY`:

```sh
security find-identity -v -p codesigning
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./build.sh --install
```

A free Apple Development certificate is enough. Xcode can create one under Settings → Accounts → Manage Certificates. `build.sh` never picks an identity from your keychain on its own.

Issues and pull requests are welcome. Please keep it small, local and network-free.

## License

MIT. Copyright 2026 Dan Resnic. See [LICENSE](LICENSE).

SayHey is an independent project, not affiliated with or endorsed by OpenAI.
