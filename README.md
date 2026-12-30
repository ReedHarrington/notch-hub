# Notch Hub

A small Mac app that lives in the notch. Point at the notch and a panel drops down with your music, calendar, files,
notes, health and what Claude Code is doing. Move away and it closes.

![The open notch](docs/pictures/home.png)

- Free, with no account and no tracking. What it keeps stays on your Mac. [Weather](#weather), [Spotify](#song-queue) and [Claude](#claude) use the internet, and only once you turn them on or use them.
- Needs macOS 26 or later. Made for a MacBook with a notch; it also works on [screens without one](#other-screens).
- Written in Swift, with no other packages.

The features are inspired by [boring.notch](https://github.com/TheBoredTeam/boring.notch). None of its code is used.

[Install](#install-or-update) · [Pictures](#pictures) · [How each part works](#how-each-part-works)

## Install or update

The app is built on your own Mac. In Terminal, first get Apple's Command Line Tools, if you do not have them, and wait until they are installed:

    xcode-select --install

Then get the app and install it. The certificate is needed once on each Mac:

    git clone https://github.com/ReedHarrington/notch-hub.git ~/notch-hub
    cd ~/notch-hub
    ./scripts/make-certificate.sh
    ./scripts/install-app.sh

To update later, run `git pull` and then `./scripts/install-app.sh` in the same folder.

`make-certificate.sh` makes a certificate for signing the app on this Mac, kept in the login keychain. With it macOS knows
each update as the same app and keeps its permissions. Without it, or after making a new one, they have to be given again: remove
Notch Hub from the list in System Settings with the minus button, then add it.

The app has no Dock or menu bar icon. Everything that can be
set is behind the gear in the panel: opening at login, what shows beside the closed notch and on Home, files, the daily check-in,
Health, and the permissions macOS has given. Quit is there too. To start it again, open Notch Hub from Applications.

A few parts need something of your own, and the rest works without them: the song queue needs [Spotify Premium and a free developer app](#song-queue),
the Claude tab needs [Claude Code](#claude), Health needs an [iPhone](#you), and Send to Claude needs a git project with an `inbox` folder at `~/Documents/GitHub/notes`.

## Pictures

The names, songs, notes and health numbers in these pictures are invented.

**Closed.** While something plays, its cover sits beside the notch. Volume, charger and Claude signs show there too.

![The closed notch](docs/pictures/closed.png)

| | |
|---|---|
| **Home**<br>The song that is playing, your next events with a Join button, the weather, today's steps, and a pixel cat.<br><br>![Home](docs/pictures/home.png) | **Play on**<br>See which device Spotify plays on, and click another to take the music there.<br><br>![Play on](docs/pictures/devices.png) |
| **Song queue**<br>The next songs in Spotify. Search and add, take out, or drag them into another order.<br><br>![Song queue](docs/pictures/queue.png) | **Files**<br>Drag files in and out, or send them with AirDrop. New screenshots land here, copied and ready to paste.<br><br>![Files](docs/pictures/files.png) |
| **Clipboard**<br>The last 30 texts you copied, kept in memory only. Off until you turn it on.<br><br>![Clipboard](docs/pictures/clipboard.png) | **Notes**<br>Type, talk or draw. Send a note to Claude, which sorts it into to-dos, reminders and ideas.<br><br>![Notes](docs/pictures/notes.png) |
| **Meetings**<br>Records a call and writes it down as it is said, all on this Mac.<br><br>![Meetings](docs/pictures/meeting.png) | **Claude Code**<br>Every chat with its current step, and a box for a short question.<br><br>![Claude Code](docs/pictures/claude.png) |
| **Permission questions**<br>See the full command, then Allow or Deny without leaving what you do.<br><br>![Permission questions](docs/pictures/claude-ask.png) | **You**<br>Activity rings, steps and heart rate from your iPhone, with mood, water and a journal.<br><br>![You](docs/pictures/you.png) |
| **Journal**<br>Every entry with its time, by day. Type it or say it.<br><br>![Journal](docs/pictures/journal.png) | **Week and month**<br>Mood, water, activity and journal side by side.<br><br>![Week and month](docs/pictures/report.png) |
| **Batteries**<br>Time left, watts and health of this Mac, and the level of your iPhone, Watch, AirPods and keyboard.<br><br>![Batteries](docs/pictures/batteries.png) | **Quick launch**<br>Apps, folders and websites in one click, beside how busy this Mac is.<br><br>![Quick launch](docs/pictures/launch.png) |
| **Settings**<br>Everything that can be set, and Export all for your data.<br><br>![Settings](docs/pictures/settings.png) | |

## How each part works

## Song

Shows whatever plays on this Mac, in any app or browser tab. Click or drag the bar to jump. While something
plays, its cover shows beside the closed notch.

macOS tells only its own programs what is playing. So the app starts the perl that comes with macOS and has it
load a small library, `Sources/MediaBridge`. This is not a public interface: a macOS update can break it.

## Song queue

Click the cover, or the list button beside the player, to see the songs that come next in Spotify. Type to find a song and
press plus to add it. Minus takes a song out: Spotify lets no other app remove a song from its queue, so the notch hides it and
skips it the moment it starts. That works while Notch Hub is running, and is forgotten when it quits.

While a song plays, the line under the artist says where: the device Spotify plays on, or for sound from this Mac its output, such as AirPods or the speakers.
Without the Spotify sign-in it always names the output of this Mac.
Click it to see the other devices Spotify can play on, and click one to take the music there. A device shows up once Spotify is open on it.

The heart beside the player shows whether the song is in your Liked Songs, and puts it there or takes it out. It follows changes made in Spotify within ten seconds while
the notch is open, and is faint while Spotify has not said yet. If you signed in before the heart
was there, Spotify asks once more when you first click it.

The list always shows 20 songs. Spotify tells other apps only what is left of the album or playlist, so when that is short the
notch adds songs from your Liked Songs. When nothing is left in Spotify, the notch gives it the first of them, so they really play.
That starts once you have opened the list, and needs the same yes as the heart.

Drag a song to move it. Spotify has no way to change the order either, so the notch tells it to play the list as shown, from where the
song is now. There can be a tiny gap in the sound, shuffle goes off, and after the songs in the list the playlist or album
does not go on. Songs can be moved only while Spotify plays.

It needs Spotify Premium and a free developer app of your own. Make one at <https://developer.spotify.com/dashboard>
and give it the redirect address `http://127.0.0.1:8732/callback`. Then paste its Client ID in the notch and sign in
in your browser. Notch Hub never sees your password. It may only see and control what plays, and keeps the sign-in in
`~/Library/Application Support/Notch Hub/spotify.json`, readable only by your user. Spotify ends it after 180 days; then sign in
again. Disconnect Spotify, in the menu of the search field, deletes it.

## Shelf

Drag a file to the notch and the shelf opens. Drag it out again later, double-click to open it, or send
everything with AirDrop. The shelf only remembers where files are: they are not copied or moved, and taking
one off the shelf never deletes it.

## Screenshots

Every new screenshot is copied, ready to paste, and put first on the shelf. The panel opens with it for five seconds, or for
as long as you point at it, and then goes back to the tab you had. A panel you already have open stays as it is. The last ten stay there; the files
themselves stay where macOS saves them. Point at a picture on the shelf and click the pencil to draw on it, then
send it to Claude with a few words. macOS shows a small preview in the corner first and saves the file about five
seconds later. To skip that wait, press Command-Shift-5, open Options and turn off "Show Floating Thumbnail".

The app watches the folder where screenshots are saved, and the Desktop, where macOS puts them unless you choose another
folder. For the Desktop macOS asks first. To keep the Desktop clear, press Command-Shift-5, open Options and choose Other Location.
Since macOS 27 that setting is called `location-screenshot`; the older `location` is ignored. The app follows the next time you open the panel. It takes only pictures macOS marked as screenshots. Settings > Files turns this off.

## Weather

A line on Home shows the weather now, today's high and low, the chance of rain, sunrise and sunset. After you
click "Show weather" and allow it, the app sends your position, rounded to about 10 km, to
[Open-Meteo](https://open-meteo.com/) at most every 20 minutes, and only when you open the panel. The weather
data is by Open-Meteo.com under CC BY 4.0. Its free service is for non-commercial use.

## Line of the day

A small pixel cat lives at the top of Home. It blinks, dances while music plays, sleeps from 10 PM to 7 AM, and looks tired
when the battery is at 20% or less. Click it to pet it. Settings > Home turns it off.

Home says hello with the first name of your Mac account. Under the tab icons, Home shows a short line of encouragement, a new one each day. The lines are in
`Sources/NotchCore/DailyWord.swift`; change them or add your own there.

## Tabs

Point at a tab to open it; no click needed. The panel opens again on the tab you left. The mirror and the options menu still need a click.

## Keyboard

A pointer left on the panel for three minutes closes it.

Control-Option-N opens and closes the panel from any app. Then the arrows or 1 to 9 change the tab, Space plays
or pauses, and Escape closes. No key answers Claude: Allow and Deny need a click.

## Swipes

Two fingers on the trackpad, with the pointer just beside the closed notch: left plays the next song, right the one before, and down
opens the panel. On Home, or on the row of tabs, sideways skips too and up closes the panel. Settings > General turns this off.

## Quick launch and this Mac

The page with the four squares opens apps, folders and websites with one click. Press plus to add one, or drag it to the
notch and then onto the four squares; click with two fingers to remove it. There is room for 12. The right side shows how hard the processor and graphics work, the memory in use and the free disk
space. It is read only while the page is open.

## Other screens

The panel goes to the screen your pointer is on. A screen without a notch has nothing to see until something plays or happens;
push the pointer against the middle of the top edge to open the panel. It stays away from full-screen apps there.

## Notes

One page to write on and draw on. While you type, the panel stays open until you press Escape or click elsewhere.
Everything is saved by itself, on this Mac, in `~/Library/Application Support/Notch Hub/notes`. Undo also
brings back a cleared drawing, until the app quits.

Nothing leaves the page until you press Send to Claude. Then the note goes into `inbox/` of the private notes
project, `~/Documents/GitHub/notes`, with the drawing as a picture, and the page is cleared. The app saves it to
GitHub with git. Without a connection the note stays in the inbox and goes out with the next one. Claude sorts
the inbox into to-dos, reminders and ideas, by the rules in that project's `CLAUDE.md`. macOS asks once whether
Notch Hub may use the Documents folder, and may ask again after an update.

History shows every note you sent, by day, with its drawing; click one to read, change or copy it. A
changed note goes back to New, so Claude brings the lists up to date; drawings cannot be changed. New means it waits
for Claude, Sorted means its points are on a list. To do, Reminders and Ideas show the lists Claude keeps. Click a
circle to tick something off, and again to open it. Home shows the reminders for today and late ones until you tick them.

Point at a note or a line and click the trash button twice to delete it. A note goes to the Mac's Trash with its
drawing, and points that came only from it leave the lists. GitHub keeps older versions of the project, so the text
can still be found there by someone with access to it.

The microphone button writes down what you say, on this Mac. That sound is not kept.

## Meetings

The microphone at the top right starts a recording from any tab, and the red button in its place stops it. Changing tabs or
closing the panel does not. A red dot stays beside
the closed notch meanwhile, and the Mac does not fall asleep on its own. The app records the microphone and the sound
the Mac plays, so it also hears the other people in a call, and writes everything down as it is said. macOS asks once
for each of the two. Two small signs show whether each was heard.

In a call the text says "Me" and "Others". In one room there is a single microphone, so it cannot tell people apart.
Anything else the Mac plays, such as music, is recorded too. Headphones give the cleanest text. Names and words can be wrong.

Recordings are listed in Notes, under History and Meetings. Read or copy the text, show the sound in Finder, delete it to the
Trash, or press Send to Claude. Only the text is sent, to the private notes project, where Claude writes a summary and
adds your own to-dos. Sound and text are in `~/Library/Application Support/Notch Hub/meetings`; nothing leaves this
Mac before you send it. Many places require that everyone agrees to being recorded, so ask first.

## You

A tab for yourself: your mood, glasses of water, and a journal, all kept by day. Click a drop to have drunk that much, and the last full one to take it back. Until all three are done, a small wave
beside the notch asks for what is missing: after five minutes at the Mac, then every 30 (or 15 or 60, see Settings > Check-in). Point at it to answer.
It asks about the journal only from five in the afternoon, asks nothing before six in the morning, and stays quiet during a recording.
 Open the tab and type: the
keyboard goes there by itself. Return (or Log) puts it on today's page with the time; Shift-Return makes a new line. History shows the pages by day,
where they can also be changed. Words you do not log stay in the box, and go on that day's page when the day is over. Talk writes down what you say, on this Mac, and
leaves it in the box to read over and log. The sound is not kept. Until you type, the panel closes as usual when the pointer leaves. After an hour at the Mac a small
silent sign beside the notch says it is time to stand, and again every half hour. Five minutes away counts as a break; Settings > Check-in turns the
sign off. The journal has one page a day, and earlier days can be read and changed. Point at an entry
under History to delete it, which cannot be undone. Settings > General > Export all copies the
journal, notes, lists, meetings with their sound, and a table of mood, water and health into one new folder. The Spotify sign-in and the
key of the iPhone stay out of it. All of it is only in
`~/Library/Application Support/Notch Hub/days.json` on this Mac, not encrypted by the app. It is not sent to Claude or GitHub.

Report (or a click on the rings) shows the last 7 or 30 days: mood, water, steps, move, exercise, stand and journal, a column for each day.
Point at a day for its numbers, click it to read that day. Averages leave out days without a number.

Macs have no Apple Health data, so the iPhone sends it over your Wi-Fi, without iCloud. Press Send to iPhone: the app makes a
shortcut called "Notch Health" for this Mac and opens AirDrop. Add it on the iPhone, run it there once, and allow Health and the local
network. It sends today's move calories, exercise minutes, stand hours, steps and last heart rate. Each goes on its own,
with the values of the last weeks and their days, and the app keeps a number for each day, so the first time already fills the report. Today's steps also stand on Home; click them for the rest. A kind without any data at all, such as stand hours
without a Watch, makes the iPhone say so, but the others have arrived by then. To keep them fresh, make an
automation in Shortcuts on the iPhone: when an app you use often is opened, run Notch Health, Run Immediately. On other
networks the shortcut does nothing: it first compares the start of the iPhone's address with the networks it was made for.
When this Mac is on a new Wi-Fi, a sign beside the notch says so once, and the You tab shows Send again. The new shortcut works there and on
the last networks it worked on, up to five, so each place needs it only once. Replace the old one on the iPhone. At home with the Mac asleep, the iPhone says it could not connect. A locked iPhone does not share Health data.
Goals are not sent, so set them in Settings > Health.
The iPhone's battery comes along, even while it is locked. At 20% or less it shows beside the notch.

While this is on, the app listens on port 8733, only for devices on the same network, and takes nothing without the secret key that is in
your shortcut. So do not share that shortcut. The numbers and the key cross your Wi-Fi without encryption of their own, so use this
on a network you trust. Apple's signing service sees the shortcut, with the key and this Mac's network name, but no Health data. The
switch in Settings > Health turns it off. `scripts/make-shortcut.py` makes the pattern for the shortcut again after a change.

## Clipboard

Off until you turn it on in its tab. Then it keeps the last 30 texts you copy, in memory only: they are gone
when the app quits. It skips what password managers mark as secret. A password copied from anywhere else is
kept like any text, so clear the list or turn it off if that matters.

## Calendar, reminders and mirror

The calendar shows the next three events of the coming week, with a Join button for Zoom, Meet, Teams, Webex
and FaceTime links. The list button switches to your three most urgent reminders; clicking a circle ticks one
off. The mirror uses the camera only while you see it; nothing is recorded. macOS asks for
permission the first time you use each.

## Claude

The Claude logo beside the notch, small and dim, turns while Claude Code works, and a bright hand appears when it needs you. The Claude tab
lists every chat with its name, its current step or the last thing Claude said, and the time. A click opens that chat
in the Claude app, or brings the terminal forward; the cross takes a finished one off the list. The names and lines come
from the records Claude Code keeps in `~/.claude/projects`, read only while the tab is open and stored nowhere else.
Their format and the link into the Claude app are not documented and may change; then the folder name shows instead. Pointing at the logo or the hand opens that tab. To connect it:

    ./scripts/connect-claude.py --show     # print the lines it adds, change nothing
    ./scripts/connect-claude.py            # add them to ~/.claude/settings.json, after saving a copy
    ./scripts/connect-claude.py --remove   # take them out again

Claude Code then runs a tiny helper inside the app at each step. The helper notes the session's id, folder
name, state, time, process and app in `~/Library/Application Support/Notch Hub/claude`. It also keeps a few
words about the current step, such as "Editing App.swift" or the short description Claude gives a command. It
keeps no prompts or files and sends nothing anywhere.

The box at the bottom asks Claude a short question and shows the answer in the panel. It needs Claude Code for the
Terminal, signed in once with `claude`, and uses the limits of that account. Each question stands alone, without
tools, files or the web, and Claude Code is told not to save it.

When Claude asks for permission, the tab shows the full command with Allow and Deny. Claude's own question
stays open too, and the first answer counts. The command is stored in that folder only while the question is
open. Hidden characters are made visible, and anything longer than 20,000 characters has to be answered in
Claude. Any program you run could write an answer there too, just as it could change your Claude settings.
Sessions in the cloud are not shown.

While Claude works the Mac does not fall asleep on its
own; the screen still turns off, and closing the lid still sleeps. This stops when the battery is at 20% or a
session has been silent for two hours. Settings > General turns it off.

## Batteries

Point at the battery percentage at the top for the time this Mac has left, or until it is full, the watts it uses, its charger, health and
charge cycles, and the level of everything connected over Bluetooth. Green is charging, yellow is 20% or less.

An iPhone tells its own level, charging speed, health and cycles, and that of its Apple Watch once it trusts this Mac: connect it with a cable, tap Trust, and in Finder tick
"Show this iPhone when on Wi-Fi" to do without the cable from then on. This uses Apple's MobileDevice library, as Finder does. That library is not
public, so a later macOS may change it. The app reads only the battery. A sleeping iPhone does not answer, so the last level stays with its time.
When you plug it into this Mac, its level shows beside the notch with a green number.

When AirPods or other headphones connect to this Mac, their level shows beside the notch for a moment, and it stays on Home while they
are connected. It is the emptier side; the tooltip has both sides and the case. The app asks Apple's `system_profiler`, at most every two
minutes while the panel is used.

## Volume and charger

A volume change, or plugging the charger in or out, shows beside the notch for a moment. macOS still shows its
own volume display too, unless you choose "Replace volume and brightness displays" in Settings. The app then
handles those keys itself, which needs Accessibility permission. Brightness works for the built-in screen.
If the switch says it waits for Accessibility, see "Install or update".

## Checks

    swift run Checks
    "dist/Notch Hub.app/Contents/MacOS/NotchHub" --preview <folder>

The second saves pictures of the panel in each state. `--gallery docs/pictures` makes the pictures above again. `--hear <sound file>` prints what the notes page would write down, and
`--meet <my sound> <their sound> <folder>` records a pretend call from two sound files. `--pretend-sound <my sound> <their sound>` runs the app with those in place of the microphone.

`scripts/make-icon.swift` draws the app icon. After changing it, run:

    swift scripts/make-icon.swift /tmp/AppIcon.iconset
    iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns
