# Installing Nookwell

You do not need Xcode or any developer tools. These steps take about two minutes.

## 1. Download

1. Sign in to GitHub (downloads from the build page need a free GitHub account).
2. Open the Actions page: https://github.com/efczpaclasses-boop/nookwell/actions/workflows/build.yml
3. Click the newest run with a green tick.
4. Scroll down to **Artifacts** and click **Nookwell-macOS.zip**. That file downloads.

## 2. Unzip

Double-click `Nookwell-macOS.zip`. It is one archive. You should see **Nookwell** (the app).

## 3. Move it to Applications

Drag **Nookwell** into the **Applications** folder in a Finder window. This step is optional, but it keeps things tidy.

## 4. Open it the first time

Right-click (or Control-click) **Nookwell** and choose **Open**, then click **Open** again in the message that appears. After the first time, it opens normally.

Why macOS asks: Nookwell is signed on the build machine but not notarised by Apple (that needs a paid developer account), so macOS asks you to confirm before opening it.

## If macOS still will not open it

On macOS 15, the message may only offer **Done** or **Move to Bin**. If so, open **Terminal** (in Applications › Utilities), paste this line and press Return:

```sh
xattr -dr com.apple.quarantine /Applications/Nookwell.app
```

What it does: it removes the "downloaded from the internet" tag macOS put on the app, so it can open. It changes nothing else. If you kept the app somewhere other than Applications, change the path at the end to match.

Another way: try to open the app once, then go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to the Nookwell message.

## What this build can do

This build opens on Home. Home shows storage, new files in Downloads, and a folder you can pin. You can add, remove and rearrange those widgets. The sidebar can also pin Desktop, Documents, Downloads, Applications and any folder you add. Double-click a folder to open it, or a file to open it in its usual app.

You can customise the sidebar: add, rename, reorder and remove shortcuts, or apply a template. Those changes are saved for Nookwell only. They do not rename, move or delete anything on disk.

If macOS will not allow access, the window says so and explains how to allow it. Nookwell does not open System Settings for you.
