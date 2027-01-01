Pursefolk

Start it with ./pursefolk. Nothing has to be installed, and the folder can be anywhere.

What it needs:
- GTK 3 and libsecret, which most desktops have.
- A keyring, such as GNOME Keyring or KWallet. The key of your ledger is in it.
- Avahi (avahi-daemon), so that your phones find this computer again after its
  address has changed.

If a phone can't connect, a firewall may be in the way. Let TCP port 45874 through.

To have it in the menu of your desktop, run this in this folder:

  mkdir -p ~/.local/share/applications ~/.local/share/icons/hicolor/256x256/apps
  sed "s|^Exec=.*|Exec=\"$PWD/pursefolk\"|" com.roman10.pursefolk.desktop \
    > ~/.local/share/applications/com.roman10.pursefolk.desktop
  cp data/icons/256.png \
    ~/.local/share/icons/hicolor/256x256/apps/com.roman10.pursefolk.png

AI apps on this computer can use your ledger if you connect them in the app. They
start pursefolk-mcp from this folder, so connect them again after you moved it.

Your ledger is in ~/.local/share/com.roman10.pursefolk, encrypted. It stays there
when you delete this folder. Save your recovery key too: without it and without the
keyring, nobody can open the ledger.
