/// Where the source of the app is. The exception of its licence for app stores asks the app to say so.
const sourceAddress = 'https://github.com/roman10/financially';

/// Where people ask for help, report problems and send formats. Anybody can read what is written there.
/// The app only shows it, and never goes there itself.
const contactAddress = '$sourceAddress/issues';

/// The form for sending a format there, with nothing filled in: what a person shares is never part of
/// an address. It opens in their browser, if they press the button for it.
final formatForm = Uri.parse('$contactAddress/new?template=bank-format.yml');
