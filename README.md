# Pursefolk

See all your money and check every number. Pursefolk turns the files your banks give you into one clear picture, on your own devices.

It is in early development and not out yet. This repository has the source of the app for the Mac, Linux, the iPhone and Android phones.

- Website: [pursefolk.com](https://pursefolk.com/)
- Privacy: [pursefolk.com/privacy](https://pursefolk.com/privacy/)
- Questions: [open an issue](https://github.com/roman10/financially/issues). Anybody can read it, so leave out names, account numbers and bank files.

## Build it

You need Flutter 3.50.4. In this folder:

```sh
flutter pub get
dart analyze .
(cd packages/ledger && dart test)   # the same in every package but wifi
(cd packages/wifi && flutter test)
(cd app && flutter test)
```

[app/README.md](app/README.md) says how to run the app with an invented ledger. The bank files, names and amounts in the tests are invented too.

## Licence

No licence has been chosen yet, so all rights are reserved for now.
