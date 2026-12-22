# Link examples

Things you can say to your Mac with SayHey's **Open link** action. None of them needs any permission beyond the two SayHey already has.

## How to use one

1. Click the SayHey icon in the menu bar and choose **Settings…**
2. Click **Add Trigger** and type the phrase you want to say.
3. Set **Action** to **Open link**, paste the link, and press Return.

Replace anything in CAPITALS with your own value. The phrases are only suggestions. Pick anything of two or more words.

Entries marked **checked** were opened on a Mac while writing this page. The others follow the link format each app publishes. If one does not work for you, the app may have changed its format, so check that app's own help pages.

## Meetings and calls

| Say | Link | What happens |
|---|---|---|
| Hey new meeting | `https://meet.new` | Starts a new Google Meet. |
| Hey standup | `zoommtg://zoom.us/join?confno=MEETING_ID` | Zoom joins that meeting. The meeting ID is the number in the invite, without spaces. |
| Hey call mom | `facetime://EMAIL_OR_PHONE` | Starts a FaceTime call. macOS asks you to confirm before it dials. |
| Hey voice call mom | `facetime-audio://EMAIL_OR_PHONE` | The same, audio only. |

## Messages

| Say | Link | What happens |
|---|---|---|
| Hey team channel | `slack://channel?team=WORKSPACE&id=CHANNEL` | Slack jumps to one channel. **Checked.** See [finding the Slack codes](#finding-the-slack-codes). |
| Hey message Sam | `slack://user?team=WORKSPACE&id=MEMBER` | Slack opens your conversation with one person. **Checked.** |
| Hey text Sam | `sms:PHONE_NUMBER` | Messages opens that conversation, ready to type. |
| Hey email Sam | `mailto:sam@example.com?subject=Quick%20question` | A new email, already addressed. Use `%20` for spaces in the subject. |

## Start something new

| Say | Link | What happens |
|---|---|---|
| Hey new doc | `https://docs.new` | A blank Google Doc. |
| Hey new sheet | `https://sheets.new` | A blank Google Sheet. |
| Hey new deck | `https://slides.new` | A blank Google Slides deck. |
| Hey new event | `https://cal.new` | A new Google Calendar event. |
| Hey new ticket | `https://linear.new` | A blank Linear issue. |
| Hey ask Claude | `https://claude.ai/new` | A new Claude chat in your browser. |

## ChatGPT

| Say | Link | What happens |
|---|---|---|
| Hey new chat | `codex://threads/new` | ChatGPT opens on a blank conversation. **Checked.** |
| Hey my dot | `codex://dots` | ChatGPT opens your dot. **Checked.** |

OpenAI does not publish these two links. They come from the ChatGPT app for Mac itself, so they may change in a later version of that app.

## Open one specific thing

| Say | Link | What happens |
|---|---|---|
| Hey roadmap | `notion://www.notion.so/PAGE_ADDRESS` | Notion opens that page in the app. Copy the page's link and change `https://` to `notion://`. |
| Hey design file | `figma://file/FILE_KEY` | Figma opens that file in the app. The file key is the long code in the file's web address. |
| Hey my project | `cursor://file/FULL_PATH_TO_FOLDER` | Cursor opens that folder. |
| Hey focus music | `spotify:playlist:PLAYLIST_ID` | Spotify opens that playlist. The ID is the last part of the playlist's share link, before any `?`. |
| Hey drive home | `maps://?daddr=YOUR+HOME+ADDRESS` | Maps opens with directions to that address. Use `+` for spaces. |
| Hey sound settings | `x-apple.systempreferences:com.apple.Sound-Settings.extension` | System Settings opens on the Sound page. **Checked.** For Bluetooth, use `x-apple.systempreferences:com.apple.BluetoothSettings` (**checked**). |

## Run an Apple Shortcut

| Say | Link | What happens |
|---|---|---|
| Hey good morning | `shortcuts://run-shortcut?name=SHORTCUT_NAME` | Runs the Shortcut with that name. Use `%20` for spaces in the name. |

This one opens the most doors. A Shortcut can chain many steps, such as turning on a Focus, starting a timer, opening several apps or switching your lights. Build it in Apple's Shortcuts app, then point a SayHey phrase at it. Any permission a Shortcut needs is requested by the Shortcuts app, not by SayHey.

## Finding the Slack codes

A Slack link needs two codes.

- **Channel code** (starts with C): right-click the channel, choose Copy, then Copy link. It is the last part of that link.
- **Workspace code** (starts with T): open Slack in a web browser. The address bar reads `app.slack.com/client/T…/C…`. The part starting with T is the workspace code, and it is the same for every channel in that workspace.
- **Member code** (starts with U), for a person: open their profile, click the three dots, and choose Copy member ID.

The link Slack copies for a channel also works if you paste it as it is, but it goes through a browser tab first.

## Limits

- A link can only do what the target app has built a link for. If an app has no link for something, SayHey cannot reach it this way.
- Web links open in your default browser. SayHey itself still makes no network connection.
- Links to files are not supported.

SayHey is an independent project and is not affiliated with any of the apps listed here.
