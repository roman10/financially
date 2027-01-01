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

Copyright © 2026 roman10 and the Pursefolk contributors.

Pursefolk is under version 3 of the [GNU Affero General Public License](LICENSE), with an [exception](LICENSE-EXCEPTION.md) that lets it be distributed through app stores. The libraries, fonts and models that it uses have licences of their own.

To contribute, read the [contributor terms](CONTRIBUTOR-TERMS.md) first. You agree to them when you sign off your commits with `git commit -s`.
