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
  <a href="https://buymeacoffee.com/macsolution_nerd"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-support-FFDD00?logo=buymeacoffee&logoColor=black" alt="Buy me a coffee"></a>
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
  <img src="docs/styles.png" alt="EdgeDock in its styles: Tahoe, Big Sur–Sequoia, Yosemite–Catalina, Leopard–Mavericks, Tiger" width="700"><br>
  <sub>Left to right: Tahoe · Big Sur–Sequoia · Yosemite–Catalina · Leopard–Mavericks · Tiger</sub>
</p>

---

## Install

### Option 1: download (easiest)

1. Download **EdgeDock.zip** from the [latest release](https://github.com/MacSolutionNerd/EdgeDock/releases/latest).
2. Double-click the zip to unzip it, then drag **EdgeDock.app** into your **Applications** folder.
3. Open it. EdgeDock is free and isn't notarized by Apple, so macOS will say it can't check it. To open it anyway:
   - **macOS 15 Sequoia and later:** click **Done**, open **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to EdgeDock, and confirm.
   - **macOS 13–14:** right-click EdgeDock in Applications, choose **Open**, then **Open** again.

   You only need to do this once. If you'd rather not trust a downloaded app, build it yourself (Option 2): it's a single file you can read.
4. A small EdgeDock icon appears in the menu bar, and the Dock appears on your other screens.

### Option 2: build from source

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

EdgeDock works straight away with **no permissions**. Two optional ones turn on the rest of the real Dock's features. Settings shows an **Allow…** button for each one that's missing.

| Permission | What it adds | Without it |
|---|---|---|
| **Accessibility** (recommended) | Red badges on icons, minimized windows in the Dock, each app's window list in its right-click menu, and *Keep windows out from under the dock*. EdgeDock only **reads** this information, except that it moves windows out from under a dock that stays visible, if you turn that on. | Icons, folders, the Trash, and opening and switching apps all still work. |
| **Screen Recording** (optional) | Minimized windows show as a small picture of the window, like the real Dock. | Minimized windows show their app's icon. |

After allowing a permission, quit and reopen EdgeDock. If a permission stops working after an update, switch it off and on again in System Settings → Privacy & Security; macOS forgets it when the app changes.

---

## Privacy and safety

- **No network.** EdgeDock contains no networking code. Nothing leaves your Mac.
- **Screen Recording is used only for minimized-window pictures.** EdgeDock keeps a small snapshot of the front window in memory. Only windows you minimize keep theirs on disk, in `~/Library/Caches/io.github.dogaceroglu.edgedock/WindowShots`, readable only by your user account. Each picture is deleted as soon as its window comes back or closes. It never records video.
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

| Section | Options |
|---|---|
| **Screens** | One row per screen: **Automatic** (same side as your Dock), **Left**, **Right**, **Bottom** or **Off**. Remembered per screen, including tablets and virtual displays that come and go. |
| **Copy my Dock exactly** *(on by default)* | Follows this Mac's Dock settings: size, magnification, auto-hide and its timing, indicators, recent apps, "show only open apps", and the look for your macOS version. Turn it off to use EdgeDock's own settings below. Your Dock's items are copied either way. |
| **Showing and hiding** | Automatically hide and show · Open dock instantly · Activation distance · Show and hide animation · Reveal delay · Push to reveal · Keep windows out from under the dock |
| **Between screens** | Pause the pointer at the edge, or let it glide through · Delay on edges between screens |
| **Size** | Match my Dock's size · Icon size (16–128 pt) · Magnification · Resize by dragging the divider |
| **Look** | Match this Mac, or one of the other styles |
| **General** | Show in menu bar · Open at login |

Every option has an ⓘ button in the app that explains it.

---

## How it decides where to appear

1. EdgeDock reads your real Dock's position from macOS.
2. A **left** Dock lives on the screen whose left edge is furthest left; **right** is the mirror image. A **bottom** Dock already follows you between screens, so on Automatic EdgeDock adds nothing.
3. Every other screen gets a dock on the edge you picked. EdgeDock never draws on top of the real Dock.
4. If macOS has moved your real Dock off your Mac's own screen, EdgeDock shows a copy on your Mac's screen and a warning in Settings and the menu bar.
5. On an edge that borders another screen, EdgeDock uses the *Between screens* settings; on an outer edge it uses your Dock's own delay.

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
