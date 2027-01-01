# Helping with Pursefolk

**Never send a real file from your bank,** and no names, account numbers or amounts from one. Everything in this repository is public, and copies that others have made can't be taken back.

What you send is under the [contributor terms](CONTRIBUTOR-TERMS.md). You keep the copyright, and everyone gets your contribution under Pursefolk's open-source licence. **The maintainer may also offer it under other terms, including in a paid closed version.**

## Share a bank format

A format tells Pursefolk how to read one bank's CSV or Excel file. If you made one for your bank, others can use it too.

1. Import a file from your bank. If the app doesn't know it, tell the app what its columns are.
2. Open the file in the app and choose **Share this format**. You see the format, and a made-up file with the same layout.
3. Read both. Leave out any word that is a name.
4. Save them, choose **Open the form**, and paste both into [the form](https://github.com/roman10/financially/issues/new?template=bank-format.yml).

We then check that the format reads the made-up file and doesn't get in the way of other formats, and that money in and out are the right way round. If it is accepted, it comes with a later version of the app. Until then your own copy keeps working.

You can also write a format by hand. See [how formats work](packages/importer/formats/README.md).

## Request a bank

The app can't make a made-up file from a PDF yet. For a PDF, or any file that you can't get to work, [tell us which bank it is](https://github.com/roman10/financially/issues/new?template=bank-request.yml). Don't attach the file.

## Change the code

Open an issue first if the change is a large one. Sign off each commit with `git commit -s`, which says that you agree to the [contributor terms](CONTRIBUTOR-TERMS.md). Run the tests of the package that you changed, and use only invented data in them.

Pursefolk is developed in another repository, and this one gets a copy with each version. So we don't merge a pull request here directly. We take an accepted change into our source, and it comes back here with the next copy.
