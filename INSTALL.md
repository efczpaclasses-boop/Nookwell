# Installing Nookwell

You do not need Xcode or any developer tools. These steps take about two minutes.

## 1. Download

1. Sign in to GitHub (downloads from the build page need a free GitHub account).
2. Open the Actions page: https://github.com/efczpaclasses-boop/nookwell/actions/workflows/build.yml
3. Click the newest run with a green tick.
4. Scroll down to **Artifacts** and click **Nookwell-macOS**. A file called `Nookwell-macOS.zip` downloads.

## 2. Unzip

Double-click `Nookwell-macOS.zip` in your Downloads folder. GitHub wraps the app in a second zip, so if you see another `Nookwell-macOS.zip`, double-click that one too. You should end up with **Nookwell** (the app).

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

This is an early test build. It has the window, the sidebar and the colours, and nothing else yet. It does not read, move or delete any of your files.
