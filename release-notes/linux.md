Crystall for Linux is an app that talks to Crystall on your iPad, iPhone or Android device, in your own network and encrypted. It does the same as Crystall for Windows. On an iPad or iPhone it needs Crystall 1.0b93 or newer.

- **Play on the PC:** the running game of an iPad or iPhone in a window or in full screen, with sound, keyboard, mouse and controllers. Screenshots, recordings and "save what just happened" as MP4.
- **Worlds, mods, packs and screenshots:** see, copy, send and back them up, once a day by itself if you want.
- **This PC:** sends worlds and mods from the Minecraft Launcher, Prism Launcher and others to the device, and worlds back. Flatpak versions are found too.
- **Get mods:** search Modrinth and put a mod, with what it needs, straight on the device.
- **Benchmark:** start it on the device and watch the results.

**Quick start:** paste `wget -O- https://nichtpio1.github.io/crystall-ios/linux | sh` into a terminal (without wget: `curl -L` instead of `wget -O-`). It downloads Crystall, adds it to your app menu and opens it, without sudo.

**Or by hand:** download the AppImage for your processor. `x86_64` is for almost every PC and the Steam Deck, `aarch64` for ARM. Make it executable (right click, Properties, or `chmod +x Crystall-x86_64.AppImage`) and open it. Nothing has to be installed. Under Settings you can add it to your app menu. It looks for updates once a day and installs them when you say so.

If it does not find your device by itself (for example inside a virtual machine), click "Enter the address yourself" and type the address that Crystall shows on the device under "My PC".

This is a beta. Connecting an iPhone and playing its game on Debian were tried by a person; a Steam Deck was not yet.
