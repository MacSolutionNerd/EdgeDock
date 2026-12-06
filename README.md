<p align="center">
  <a href="https://buymeacoffee.com/macsolution_nerd"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-☕-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black" alt="Buy me a coffee"></a><br>
  <sub>EdgeDock is free, with no ads, no tracking and no paid version. I build it in my spare time because I wanted it myself.<br>
  If it makes your day a little easier, a coffee genuinely helps me keep developing it and update it frequently. Thank you! 🙏</sub>
</p>

<p align="center">
  <img src="docs/icon.png" width="128" alt="EdgeDock icon">
</p>

<h1 align="center">EdgeDock</h1>

<p align="center">
  <b>Your side Dock, on every screen.</b><br>
  A free macOS app that puts a copy of your left- or right-side Dock on the displays the real Dock won't go to.
</p>

<p align="center">
  <a href="https://github.com/MacSolutionNerd/EdgeDock/releases/latest"><img src="https://img.shields.io/badge/download-latest-0A84FF" alt="Download"></a>
  <a href="https://macsolutionnerd.github.io/EdgeDock/"><img src="https://img.shields.io/badge/website-EdgeDock-1d1d1f" alt="Website"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-lightgrey" alt="Universal">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license">
</p>

---

## In one sentence

If you keep your Dock **on the left or right** and use **more than one screen**, macOS shows the Dock on only one of them. EdgeDock adds an identical Dock to the others, and leaves your real one alone.

## The problem

When the Dock is at the **bottom**, it follows you: push the pointer to the bottom of any screen and the Dock comes there.

When the Dock is on the **left or right**, macOS can only put it on the **outermost edge of your whole desktop**. With two screens side by side, only one of them has that outer edge. The edge between the two screens is "inside" the desktop, so the Dock never goes there.

So every time you work on the other screen, the Dock is a long trip away, often at the far side of a different display.

The usual workarounds all cost something:

| Workaround | Downside |
|---|---|
| Move the Dock to the bottom | You lose the side Dock you prefer, and the vertical space it saves. |
| Stack the displays vertically so they share an outer edge | Your desk doesn't look like that, and moving between screens becomes up/down instead of left/right. |
| A Dock replacement app | Many are paid, some replace the Dock entirely, and few look like the real thing. |

## Who it's for

EdgeDock is for you if **any** of these sound familiar:

- **You use a side Dock with an external monitor**: a MacBook plus a monitor, or two monitors, side by side.
- **You use an iPad or Android tablet as a second screen** (Sidecar, Duet, LanView, Luna Display, spacedesk and similar). The tablet gets its own Dock you can reach with the pointer or by touch.
- **macOS keeps "stealing" your Dock to the other screen.** A side Dock jumps to whichever screen is furthest out. If that's your monitor, your MacBook's own screen loses its Dock. EdgeDock shows a copy there and tells you how to bring the real one back.
- **You work across three or more screens** and want the Dock one short move away on all of them.

You probably **don't** need it if your Dock is at the bottom (macOS already shows it on every screen) or you only ever use one display.

---

## What EdgeDock does

- **Gives every other screen its own Dock.** It finds the screen that holds your real Dock and adds an EdgeDock to the others.
- **Looks the same as the real Dock, not just similar.** Same glass, border, shadow, icon size and spacing, dividers, running-app dots, name labels and red badges, in both Light and Dark Mode. It's checked pixel by pixel against the real Dock.
- **Shows the same items, live.** Finder, pinned apps, open apps, recent apps, spacers, folders and stacks, minimized windows and the Trash, in the same order. Change your Dock and EdgeDock follows within a couple of seconds.
- **Works like the real Dock.** Click to open or switch, launch bounce, magnification, right-click menus with each app's windows, and dragging files onto apps, folders or the Trash.
- **Auto-hides like the real Dock**, with the same delay and animation speed, or stays on screen if your Dock does.
- **Behaves well on the edge between two screens.** You choose whether the pointer pauses briefly at that edge or glides straight through, and how long to rest there before the Dock appears, so crossing screens doesn't pop it open.
- **Lets you choose the edge per screen:** left, right, bottom, follow your Dock automatically, or none.
- **Tells you when your Dock wanders off** to another screen, and offers a one-click fix (rearranging the screens). It only does this when you click.
- **Has six looks** if you want something else: match this Mac, Tahoe Liquid Glass, Big Sur to Sequoia, Yosemite to Catalina, Leopard to Mavericks, and Tiger.
- **Adapts by itself.** Plug in or unplug a screen, rearrange displays, or move your real Dock, and EdgeDock rebuilds itself.
- **Is small and private.** One Swift file, no dependencies, no network access, no analytics.

<p align="center">
  <img src="docs/styles.png" alt="EdgeDock in its five styles on a Mac screen: Tahoe, Big Sur–Sequoia, Yosemite–Catalina, Leopard–Mavericks, Tiger" width="800"><br>
  <sub>Captured on a Retina screen. Left to right: Tahoe · Big Sur–Sequoia · Yosemite–Catalina · Leopard–Mavericks · Tiger</sub>
</p>

---

## Install

### Option 1: download (easiest)

1. Download **EdgeDock.zip** from the [latest release](https://github.com/MacSolutionNerd/EdgeDock/releases/latest).
2. Double-click the zip to unzip it, then drag **EdgeDock.app** into your **Applications** folder.
3. Open it. EdgeDock is free and isn't notarized by Apple, so macOS will say it can't check it. To open it anyway:
   - **macOS 15 Sequoia and later:** click **Done**, open **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to EdgeDock, and confirm.
   - **macOS 13–14:** right-click EdgeDock in Applications, choose **Open**, then **Open** again.

   You only need to do this once. If you'd rather not trust a downloaded app, build it yourself (Option 3): it's a single file you can read.
4. A small EdgeDock icon appears in the menu bar, and the Dock appears on your other screens.

### Option 2: Homebrew

```bash
brew tap macsolutionnerd/tap
```

```bash
brew trust --cask macsolutionnerd/tap/edgedock
```

```bash
brew install --cask edgedock
```

Recent Homebrew versions ask you to trust an app from a third-party tap before installing it; that's the middle line, and it trusts EdgeDock only. macOS will still ask you to allow EdgeDock the first time (see step 3 above).

### Option 3: build from source

You need Xcode or the free Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/MacSolutionNerd/EdgeDock.git
```

```bash
cd EdgeDock && ./build.sh
```

```bash
mv EdgeDock.app /Applications/ && open /Applications/EdgeDock.app
```

### Requirements

- macOS 13 Ventura or later
- Apple Silicon or Intel (universal app)

---

## First run: permissions

EdgeDock works straight away with **no permissions**. Two optional ones turn on the rest of the real Dock's features. Settings shows an **Allow…** button for each one you need that's missing.

| Permission | What it adds | Without it |
|---|---|---|
| **Accessibility** (recommended) | Red badges on icons, minimized windows in the Dock, each app's window list in its right-click menu, and *Keep windows out from under the dock*. EdgeDock only **reads** this information, except that it moves windows out from under a dock that stays visible, if you turn that on. | Icons, folders, the Trash, and opening and switching apps all still work. |
| **Screen Recording** (only if you turn on *Pictures of minimized windows*) | Minimized windows show as a small picture of the window, like the real Dock. | Minimized windows show their app's icon. |

After allowing a permission, quit and reopen EdgeDock. If a permission stops working after an update, switch it off and on again in System Settings → Privacy & Security; macOS forgets it when the app changes.

---

## Privacy and safety

- **No network.** EdgeDock contains no networking code. Nothing leaves your Mac.
- **EdgeDock doesn't look at your screen unless you ask it to.** *Pictures of minimized windows* is **off by default**. Off, EdgeDock takes no pictures and doesn't need Screen Recording.
- **When you turn it on**, nothing is captured on a schedule. macOS throws a window's picture away the moment it's minimized, so EdgeDock takes one of the **front window only** just before, and only when a minimize is likely: the pointer is on the window's buttons (the yellow one minimizes), you click its title bar (a double-click can minimize) or the menu bar (Window → Minimize), or you press ⌘ (⌘M; at most every 30 seconds per window). Pictures are 256 px at most and kept in memory. Only windows you actually minimize keep theirs on disk, in `~/Library/Caches/io.github.dogaceroglu.edgedock/WindowShots`, readable only by your user account, until the window comes back or closes. Turning the switch off deletes every picture. It never records video.
- **You can check it.** EdgeDock logs every picture it takes and why. Run `log stream --predicate 'subsystem == "io.github.dogaceroglu.edgedock"'` in Terminal to watch.
- **Your real Dock is left alone.** EdgeDock reads your Dock's settings to copy them. It changes your Dock only when you ask it to, through the same controls the real Dock has: its right-click menus (*Keep in Dock*, *Remove from Dock*, *Turn Hiding On*, *Position on Screen* and so on), dragging the divider to resize, or the auto-hide switch while *Copy my Dock exactly* is on. A change that would wipe a whole section of your Dock at once is refused.
- **Destructive actions ask first.** *Empty Trash* asks for confirmation, like Finder does.
- **Screens are only rearranged when you click** *Move Screens to the Right/Left*.

macOS may also ask once whether EdgeDock may control **Finder** (the first time you empty the Trash) or **System Events** (the first time you change a Dock setting from its menu), and for access to Downloads, Documents or Desktop the first time you open one of those stacks.

---

## Using the dock

| Action | What happens |
|---|---|
| **Rest the pointer on the screen edge** | The dock slides in (if it auto-hides). |
| **Hover an icon** | Its name appears. With magnification on, icons grow around the pointer. |
| **Click an app** | Opens it or brings it to the front. It bounces while launching, if your Dock does. |
| **Click a folder or stack** | Shows its contents, sorted the way your Dock sorts that folder. |
| **Click a minimized window** | Brings it back. |
| **Click the Trash** | Opens the Trash in Finder. |
| **Right-click an app** | Its windows, **Options** (Keep in Dock, Open at Login, Show in Finder), **Show All Windows**, **Hide**, **Quit** and **Force Quit**. |
| **Right-click the divider** | The real Dock's menu: hiding, magnification, position, minimize effect, Dock Settings… |
| **Drop files on an app / folder / Trash** | Opens them with that app / moves them there (hold ⌥ Option to copy) / moves them to the Trash. |

---

## Settings

Open them from the **EdgeDock icon in the menu bar → Settings…**, or by opening EdgeDock again from Applications or Spotlight (handy if you've hidden the menu-bar icon). While Settings is open, the docks stay visible so you can see each change.

<p align="center">
  <img src="docs/settings.png" alt="EdgeDock settings window" width="400">
</p>

Every option has an ⓘ button in the app that explains it. Here is what each one does.

### Your Dock is on another screen *(only shown when it happens)*

macOS puts a side Dock on the screen that is furthest out. If that's no longer your Mac's own screen, a box at the top says where your Dock went, and EdgeDock shows a copy of it on your Mac's screen in the meantime.

- **Move Screens to the Right / Left** rearranges the other screens to the opposite side of your Mac's screen, so macOS brings the real Dock back. Nothing moves until you click it.
- **Open Displays Settings…** lets you arrange them yourself.

### Permissions *(only shown while one is missing)*

An **Allow…** button for Accessibility, or for Screen Recording if *Pictures of minimized windows* is on. See [First run: permissions](#first-run-permissions). The row disappears once it's allowed.

### Screens

One row per connected screen, each with a short line saying what's on it right now.

| Choice | What it does |
|---|---|
| **Automatic** *(default)* | Puts the dock on the same side as your real Dock. Shows nothing if your Dock is at the bottom, because a bottom Dock already appears on every screen. |
| **Left / Right / Bottom** | Puts the dock on that edge of this screen, whatever your real Dock does. |
| **Off** | No dock on this screen. |

Your Mac's main screen belongs to the real Dock and shows **Real Dock only**, unless the real Dock has moved away (then you can choose to show a copy there or not). Choices are remembered per screen, so a tablet or virtual display gets its own setting back when it reconnects. After each change the docks show for a moment so you can see the result.

### Copy my Dock exactly *(on by default)*

**On:** EdgeDock follows this Mac's Dock settings and greys out the matching options below.

| Copied from your Dock | Where you set it on the real Dock |
|---|---|
| Size | System Settings → Desktop & Dock → Size |
| Magnification | Desktop & Dock → Magnification |
| Automatically hide and show, its delay and animation speed | Desktop & Dock → Automatically hide and show the Dock |
| Indicators for open apps | Desktop & Dock → Show indicators for open applications |
| Recent apps | Desktop & Dock → Show suggested and recent apps in Dock |
| Launch bounce | Desktop & Dock → Animate opening applications |
| Look | The Dock style of this Mac's macOS version |

**Off:** EdgeDock uses its own size, delay, magnification and style from the settings below. Your Dock's items, recent apps and indicators are still copied either way.

### Showing and hiding

| Option | Default | What it does |
|---|---|---|
| **Automatically hide and show the dock** | On | The dock hides and slides in when the pointer reaches its edge. Off keeps it on screen. With *Copy my Dock exactly* on, this is your real Dock's own setting, so the switch changes your real Dock too. |
| **Open dock instantly** | Off | The dock appears the moment the pointer touches the edge: no delay, no animation, no pause between screens. The four settings below are greyed out while it's on. Great for tablets. |
| **Activation distance** | 2 pt | How far from the edge the pointer opens the dock, up to the dock's own thickness. Raise it if the edge is hard to hit, for example with a finger on a tablet. |
| **Show and hide animation** | Same as my Dock | **Instant**, **Fast** or **Normal** slide. |
| **Reveal delay** | 0.25 s | 0 to 0.8 s. How long the pointer rests at the edge before the dock appears. |
| **Push to reveal** | Touch | **Touch**, **Light**, **Firm** or **Hard**. Above Touch, you have to keep pushing the pointer against the edge, so the dock doesn't pop up while you work near it. |
| **Keep windows out from under the dock** | On | When a dock stays visible, windows on that screen are moved out from under it, as macOS does for the Dock. Needs Accessibility. |

### Between screens

These apply when a dock sits on an edge that borders another screen, where the pointer would normally just pass through.

| Option | Default | What it does |
|---|---|---|
| **Pause the pointer at the edge** | Selected | Moving onto the next screen, the pointer stops briefly at the dock's edge. Rest there and the dock appears; keep pushing and you carry on to the other screen. |
| **Let the pointer glide through** | | No resistance between screens. Rest the pointer just inside the edge and the dock appears. |
| **Delay on edges between screens** | 0.3 s | 0.1 to 1 s. How long to rest there before the dock appears, so passing through doesn't pop it up. |

### Size

| Option | Default | What it does |
|---|---|---|
| **Match my Dock's size** | On | Uses the same icon size as your real Dock. |
| **Icon size** | 48 pt | 16 to 128 pt, when *Match my Dock's size* is off. If the dock would be taller than the screen, icons shrink to fit. |
| **Magnification** | Off | Icons grow around the pointer, like the Dock's magnification. |
| **Resize by dragging the divider** | On | Shows the Dock's resize pointer over the divider line; drag it to make the dock bigger or smaller. Like on the real Dock, this resizes your real Dock too. |

### Look

**Style:** *Match this Mac* (default), or one of: macOS Tahoe 26 Liquid Glass · macOS Big Sur to Sequoia · OS X Yosemite to Catalina · Mac OS X Leopard to Mavericks · Mac OS X Tiger and earlier. Each one adapts to Light and Dark Mode where the original did. Available when *Copy my Dock exactly* is off.

**Pictures of minimized windows** *(off by default)*: shows a minimized window as a small picture of itself, like the real Dock, instead of its app's icon. Needs Screen Recording, and takes a picture only right before a likely minimize. See [Privacy and safety](#privacy-and-safety).

### General

| Option | Default | What it does |
|---|---|---|
| **Show in menu bar** | On | The EdgeDock menu-bar icon, with one line per screen to switch it quickly and a warning if your Dock has moved. When hidden, open EdgeDock again from Applications or Spotlight to get to Settings. |
| **Open at login** | Off | Starts EdgeDock when you log in. It also appears in System Settings → General → Login Items. |


---

## How it decides where to appear

1. EdgeDock reads your real Dock's position from macOS.
2. A **left** Dock lives on the screen whose left edge is furthest left; **right** is the mirror image. A **bottom** Dock already follows you between screens, so on Automatic EdgeDock adds nothing.
3. Every other screen gets a dock on the edge you picked. EdgeDock never draws on top of the real Dock.
4. If macOS has moved your real Dock off your Mac's own screen, EdgeDock shows a copy on your Mac's screen and a warning in Settings and the menu bar.
5. On an edge that borders another screen, EdgeDock uses the *Between screens* settings; on an outer edge it uses your Dock's own delay.

---

## Questions people ask

**Why does my Mac's Dock only show on one monitor?**
When the Dock is on the left or right, macOS puts it only on the screen with the outermost left or right edge of your whole desktop. The other screens never get it. EdgeDock adds a copy of the Dock to those screens.

**How do I get the Dock on my second monitor (or on every screen) with the Dock on the side?**
macOS can't do it by itself: only a Dock at the bottom moves between screens. Install EdgeDock and every other screen gets its own side Dock, while your real Dock stays where it is.

**My Dock moved to my external monitor and disappeared from my MacBook. How do I get it back?**
macOS put it on the screen that's furthest to that side. In System Settings → Displays → Arrange, move the external screen to the other side of your MacBook, or let EdgeDock do it with one click (*Move Screens to the Right/Left*). Until then, EdgeDock shows a copy of your Dock on your MacBook's screen.

**Can I have the Dock on my iPad (Sidecar) or Android tablet used as a second screen?**
Yes. A tablet used as a display is just another screen to macOS, so EdgeDock gives it its own Dock, which you can tap.

**Is there a free alternative to a Dock replacement app?**
EdgeDock is free and open source (MIT). It doesn't replace your Dock: it copies it, and looks the same as the real one.

**Does EdgeDock change or replace my real Dock?**
No. It only reads your Dock's settings. It changes your real Dock only when you use the same controls the real Dock has, such as *Keep in Dock* or *Turn Hiding On* in its right-click menu.

**Does it work on Apple Silicon and Intel, and which macOS?**
Both, on macOS 13 Ventura or later, including macOS 15 Sequoia and macOS 26 Tahoe.

---

## Limitations

- **Stacks open as a list**, not as a fan or grid.
- **Rearranging items by dragging** inside EdgeDock isn't supported. Rearrange your real Dock and EdgeDock follows.
- **App-specific menu items** that apps give only to the real Dock (for example an app's own recent documents) aren't shown.
- EdgeDock is a copy that runs alongside the real Dock. macOS allows only one real Dock.

---

## Uninstall

1. Turn off **Open at login** in Settings if you turned it on.
2. Menu-bar icon → **Quit EdgeDock**, then delete `EdgeDock.app`.
3. Optionally remove its settings and cached pictures:

```bash
defaults delete io.github.dogaceroglu.edgedock; rm -rf ~/Library/Caches/io.github.dogaceroglu.edgedock
```

---

## Support

EdgeDock is free. If it saves you a few trips across the desk every day and you'd like to say thanks:

<p align="center">
  <a href="https://buymeacoffee.com/macsolution_nerd"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-☕-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black" alt="Buy me a coffee"></a>
</p>

Bug reports and ideas are welcome in [Issues](https://github.com/MacSolutionNerd/EdgeDock/issues).

## License

[MIT](LICENSE) © MacSolutionNerd
