# Widget eraser

Erase parts of any [Serpantinum](https://serpantinum.dev) desktop widget, or put the wallpaper's character in front of it.

![The clock behind a bird from the wallpaper](desktop.jpg)

## Use

Open the desktop widget editor, select a widget and press 󰇾 in its controls.

- Left drag erases, right drag brings back, the wheel changes the brush size, Esc or **Done** leaves.
- **Auto** finds the subject of the wallpaper and lets it cover the widget. It looks again when the wallpaper changes.
  **Finds** picks what to look for on this wallpaper: drawn characters, people and objects, or everything nearer than
  a distance you choose. Not for video wallpapers.

Turning the plugin off shows your widgets whole again. What you erased is kept for when you turn it back on.

## Auto mode needs rembg

The brush works without anything else. For auto, run `setup.sh` from the plugin's folder once. It needs
[uv](https://docs.astral.sh/uv/) and installs [rembg](https://github.com/danielgatis/rembg) (about 400 MB) into the
plugin's own data folder.

The first use downloads the models to `~/.rembg`: about 170 MB each for characters and for photos, 100 MB for distance.
They come from GitHub and Hugging Face, and are checked after the download.
Your wallpaper never leaves the computer.

## Permissions

- **Run commands**: starts `cutout.py`, which finds the subject. Only when a widget is on auto.
- **Internet**: `cutout.py` downloads the models, only on the first use of auto. Nothing is uploaded.
- **Wallpaper**: reads which wallpaper is on which screen.

## How it works

The plugin SDK has no way to change the shell's own widgets, so this uses parts outside it (`qs`, `qs.widgets`,
`qs.reusables`). It changes no shell files, and the top of `Main.qml` explains it.

MIT license.
