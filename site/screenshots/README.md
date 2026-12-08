# Screenshots

Drop these PNGs here; the landing page picks them up automatically and shows a placeholder for any that are missing.

| File | What it shows |
| --- | --- |
| `window.png` | The whole window with a preview filled in. Also used as the social preview image. |
| `profiles.png` | Step 1: the source profile list with names, folders, accounts and paths. |
| `edge-running.png` | The orange banner shown while Edge is running, with **Quit Edge**. |
| `preview.png` | Step 4: the preview summary with sizes, what's left out and warnings. |
| `log.png` | The log after a clone (or a dry run). |

## Retaking them

1. `./scripts/screenshot-demo.sh setup` builds a fake Edge folder in `~/ProfileSmithDemo` and points the app at it.
2. Pick **Personal** as the source, keep **New profile**, and click **Preview**.
3. Press ⌘⇧4 then Space, and click the window. That's `window.png`.
4. Open Edge to get the banner for `edge-running.png`, then quit it. (The demo folder is called "Microsoft Edge", so a running Edge Stable counts.)
5. Turn on **Dry run** and run it for `log.png`. Crop the rest out of `window.png`.
6. `./scripts/screenshot-demo.sh clean` points the app back at Edge and deletes the demo folder.
