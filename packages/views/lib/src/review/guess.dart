import 'package:ledger/ledger.dart' show BankText;

import '../shared/names.dart';

/// What tells what something was for, by the account for it. Only words that mean the same wherever
/// they are, and names that everybody here knows. All words of a name have to be there in a row.
const _words = {
  'Expenses:Eating-Out':
      'bakery, bar, bbq, bistro, brasserie, breakfast, brunch, burger, cafe, caffe, cake, cakes, '
      'canteen, chicken, coffee, coffeeshop, confectionery, congee, cuisine, curry, deli, dessert, '
      'desserts, dimsum, dim sum, diner, dining, dinner, dumpling, dumplings, eatery, eating house, '
      'espresso, food, food court, gelato, grill, hawker, hotpot, hot pot, ice cream, izakaya, juice, '
      'kebab, kitchen, kopi, kopitiam, laksa, lunch, makan, malatang, mala tang, mookata, nasi, '
      'noodle, noodles, patisserie, pizza, pizzeria, porridge, prata, ramen, restaurant, restaurants, '
      'rice, salad, satay, seafood, snack, snacks, soba, soup, steakhouse, steamboat, sushi, tea, teh, '
      'teppanyaki, toast, trattoria, udon, wanton, yakiniku, yakitori, '
      '4 fingers, ajisen, astons, awfully chocolate, bak kut teh, baskin robbins, bengawan solo, '
      'boon tong kee, boost juice, breadtalk, burger king, cedele, chagee, chateraise, crystal jade, '
      'deliveroo, din tai fung, domino s, dominos, dunkin, each a cup, five guys, foodfare, foodpanda, '
      'four leaves, genki sushi, gong cha, grab food, grabfood, haidilao, hai di lao, heytea, '
      'ichiban boshi, ichiban sushi, ichiran, ippudo, jollibean, jollibee, kfc, koi the, koufu, '
      'krispy kreme, liho, long john silver, luckin, mcdonald, mcdonalds, mixue, mos burger, mr bean, '
      'nando, nandos, ntuc foodfare, old chang kee, paris baguette, pepper lunch, pizza hut, playmade, '
      'popeyes, putien, saizeriya, saladstop, shake shack, song fa, soup spoon, starbucks, stuff d, '
      'subway, sukiya, sushi express, sushiro, swee heng, swensen, swensens, texas chicken, tim hortons, '
      'toast box, tung lok, uber eats, wingstop, ya kun, yang guo fu, yoshinoya',
  'Expenses:Groceries':
      'butcher, butchery, fairprice, fruit, fruits, greengrocer, groceries, grocer, grocery, '
      'hypermarket, market, mart, minimart, supermarket, supermart, vegetable, vegetables, '
      '7 eleven, amazon fresh, cold storage, don don donki, donki, family mart, familymart, '
      'giant super, little farms, meidi ya, ntuc, ntuc fp, phoon huat, prime supermarket, redmart, '
      'seven eleven, sheng siong, shengsiong',
  'Expenses:Transport':
      'bus, cab, cabs, carpark, diesel, ferry, lrt, metro, mrt, parking, petrol, rail, railway, '
      'ride, rides, taxi, taxis, toll, train, transit, transport, transportation, '
      'anywheel, autopass, bluesg, caltex, cdg zig, citycab, comfortdelgro, erp, esso, ez link, ezlink, '
      'getgo, gojek, gopay gojek, grab, hellobike, ktmb, lta, ryde, sbs, shell, simplygo, '
      'smrt, spc, tada, trans cab, tribecar, uber, vicom',
  'Expenses:Bills':
      'broadband, electricity, gas, insurance, internet, management corporation, mobile, postpaid, premium, prepaid, '
      'subscription, telecom, town council, utilities, utility, water, '
      'adobe, aia, allianz, amazon prime, anthropic, apple com bill, aviva, axa, careshield, '
      'chatgpt, chubb, circles life, claude ai, cloudflare, disney plus, dropbox, eldershield, etiqa, '
      'fwd, geneco, github, gomo, google cloud, google one, google storage, google workspace, '
      'great eastern, hsbc life, icloud, income insurance, keppel electric, manulife, medishield, '
      'microsoft, msig, myrepublic, netflix, ntuc income, openai, pacificlight, patreon, prudential, '
      'sembcorp power, senoko, simba telecom, singapore power, singlife, singtel, sompo, sp digital, '
      'sp group, sp services, spotify, starhub, tokio marine, tuas power, viewqwest, whizcomms, '
      'youtube, youtubepremium',
  'Expenses:Kids':
      'child care, childcare, enrichment, kids, kindergarten, playground, preschool, school, '
      'student care, toy, toys, tuition, tutor, '
      'etonhouse, kiddy palace, kiztopia, kumon, learning lab, mindchamps, mothercare, my first skool, '
      'pcf, sparkletots, toys r us',
  'Expenses:Shopping':
      'apparel, boutique, clothes, clothing, department, fashion, jewellery, jewelry, outlet, '
      'shirt, shoe, shoes, shopping, tax free, '
      'adidas, aliexpress, amazon, bata, best denki, carousell, challenger, charles keith, cotton on, '
      'crocs, daiso, decathlon, ebay, gain city, harvey norman, isetan, lazada, love bonito, miniso, '
      'muji, mustafa centre, nike, puma, qoo10, sephora, shein, shopee, skechers, takashimaya, tangs, '
      'taobao, temu, uniqlo, yue hwa, zalora, zara',
  'Expenses:Household':
      'aircon, cleaning, curtains, furniture, handyman, hardware, homeware, household, laundry, '
      'lighting, pest control, plumber, plumbing, renovation, '
      'castlery, fortytwo, helpling, hipvan, home fix, horme, ikea, mr diy, selffix',
  'Expenses:Health':
      'acupuncture, clinic, clinics, dental, dentist, doctor, fitness, gym, haircut, hairdresser, '
      'hospital, medical, optical, optician, pharmacies, pharmacy, physiotherapy, polyclinic, '
      'polyclinics, salon, spa, tcm, yoga, '
      'activesg, eu yan sang, fullerton health, gleneagles, guardian, healthway, kkh, mount elizabeth, '
      'nuh, owndays, qb house, sgh, singhealth, tan tock seng, ttsh, virgin active, watsons',
  'Expenses:Travel':
      'airline, airlines, airport, airways, flight, flights, hostel, hotel, hotels, inn, luggage, '
      'resort, resorts, ryokan, travel, '
      'agoda, airalo, airasia, airbnb, booking com, cathay pacific, expedia, hilton, holafly, hostelworld, '
      'hyatt, jetstar, kkday, klook, marriott, qantas, saily, scoot, singaporeair, traveloka, trip com, zipair',
  'Expenses:Books':
      'book, books, bookshop, bookstore, bookstores, library, magazine, newspaper, '
      'audible, epigram, kindle, kinokuniya, popular book',
  'Expenses:Tax':
      'comptroller of income tax, income tax, inland revenue, iras, property tax, tax, taxs',
};
const _wordsForIncome = {
  'Income:Salary': 'payroll, sala, salary, wages',
  'Income:Interest':
      'bonus interest, coupon, interest, '
      'sbjan, sbfeb, sbmar, sbapr, sbmay, sbjun, sbjul, sbaug, sbsep, sboct, sbnov, sbdec',
  'Income:Dividends': 'dividend, dividends, reit, reits',
  'Income:Other-Income': 'cash back, cash rebate, cashback, gst voucher',
};

/// The same for a business. What it buys is for other things than what a household does.
final _companyWords = {
  'Expenses:Software-And-Hosting':
      'app store, cloud, domain, domains, hosting, saas, software, subscription, '
      '1password, adobe, akamai, amazon web services, anthropic, apple developer, atlassian, auth0, '
      'aws, backblaze, bitbucket, canva, chatgpt, claude ai, cloudflare, cursor, datadog, '
      'digitalocean, docker, dropbox, elevenlabs, expo, fastly, figma, firebase, github, gitlab, '
      'godaddy, google cloud, google one, google storage, google workspace, grammarly, heroku, hetzner, '
      'hubspot, intercom, jetbrains, linode, mailgun, microsoft, miro, mongodb, namecheap, neon tech, '
      'netlify, notion, openai, openrouter, ovh, perplexity, porkbun, postman, postmark, quickbooks, '
      'replit, sendgrid, sentry, slack, squarespace, supabase, twilio, vercel, vultr, webflow, wix, '
      'wordpress, xero, zapier, zendesk, zoho, zoom',
  'Expenses:Contractors': 'contractor, contractors, freelance, freelancer, fiverr, toptal, upwork',
  'Expenses:Salaries-And-CPF': 'cpf, cpf board, central provident fund, payroll, salaries, salary, skills development levy, wages',
  'Expenses:Professional-Fees':
      'accountant, accountants, accounting, advisory, advocates, audit, auditor, auditors, bookkeeping, '
      'consultancy, consulting, corporate secretary, corporate services, law, lawyer, legal, notary, '
      'secretarial, solicitors, trademark, osome, sleek',
  'Expenses:Marketing':
      'ads, advertisement, advertising, exhibition, marketing, printing, sponsorship, '
      'facebk, facebk ads, google ads, linkedin, mailchimp, meta ads, meta platforms, reddit ads, '
      'tiktok ads',
  'Expenses:Travel': '${_words['Expenses:Travel']}, ${_words['Expenses:Transport']}',
  'Expenses:Meals-And-Entertainment': _words['Expenses:Eating-Out']!,
  'Expenses:Office-And-Equipment':
      'aircon, broadband, cleaning, computer, computers, courier, electricity, electronics, furniture, '
      'hardware, internet, office, postage, stationery, telecom, utilities, '
      'apple store, best denki, challenger, circles life, dell, dhl, fedex, ikea, lenovo, myrepublic, '
      'ninja van, popular book, sim lim, singpost, singtel, sp digital, sp group, sp services, starhub, '
      'viewqwest',
  'Expenses:Rent':
      'coworking, office rental, rent, rental, tenancy, justco, regus, the great room, wework',
  'Expenses:Insurance':
      'insurance, aia, allianz, aviva, axa, chubb, etiqa, fwd, great eastern, income insurance, msig, '
      'ntuc income, prudential, singlife, sompo, tokio marine',
  'Expenses:Tax-And-Government-Fees':
      '${_words['Expenses:Tax']}, acra, bizfile, corppass, gst, intellectual property office, ipos, '
      'ministry of manpower, mom',
  // What a business gives back to a customer.
  salesIncome: 'refund, refunds, payment that failed, chargeback, dispute',
};
const _companyWordsForIncome = {
  salesIncome: 'card payment, invoice, inv, sale, sales',
  'Income:Interest': 'bonus interest, interest',
  'Income:Other-Income': 'cash back, cash rebate, cashback, grant, reward, rewards',
};

/// These are for what a bank or a card costs, and with money in for what it gave back of that.
const _wordsForFees =
    'admin fee, annual fee, bank charge, bank charges, card fee, custody fee, dcc fee, '
    'finance charge, finance charges, fx fee, late charge, late charges, late fee, membership fee, '
    'platform fee, service charge, service fee, stripe fee, transaction fee, transfer fee, '
    'withdrawal fee';
const _feesAccount = 'Expenses:Fees';
const _wordsForCash = 'atm, cash deposit, cdm, wdl, withdrawal, withdrawals';

/// Those that people from here mostly pay in with a card while they are there. Many things from
/// abroad are bought from home in others, such as dollars.
const _onTrips = {
  'AED',
  'CNY',
  'HKD',
  'IDR',
  'JPY',
  'KHR',
  'KRW',
  'LAK',
  'LKR',
  'MOP',
  'MYR',
  'PHP',
  'THB',
  'TWD', //
  'VND',
};

typedef _Phrases = Map<String, List<(List<String> words, String account)>>;

final _phrases = _byFirstWord(_words), _phrasesForIncome = _byFirstWord(_wordsForIncome);
final _companyPhrases = _byFirstWord(_companyWords),
    _companyPhrasesForIncome = _byFirstWord(_companyWordsForIncome);

/// By the first word, the longest first.
_Phrases _byFirstWord(Map<String, String> accounts) {
  final phrases = <String, List<(List<String>, String)>>{};
  for (final MapEntry(key: account, value: list) in {
    ...accounts,
    _feesAccount: _wordsForFees,
    cashAccount: _wordsForCash,
  }.entries) {
    for (final phrase in list.split(', ')) {
      final words = phrase.split(' ');
      (phrases[words.first] ??= []).add((words, account));
    }
  }
  for (final some in phrases.values) {
    some.sort((a, b) => b.$1.length.compareTo(a.$1.length));
  }
  return phrases;
}

final _word = RegExp(r'\p{L}+', unicode: true);
final _wordOrNumber = RegExp(r'\p{L}+|\d+', unicode: true);

/// The words of a text, small and without numbers.
Iterable<String> wordsIn(String text) =>
    _word.allMatches(text.toLowerCase()).map((match) => match[0]!);

/// What a text sounds like: an account of [_words], or the one for fees or cash. Null if it has none
/// of the words, or if they are about different things.
///
/// It is for a person who has sorted nothing yet, and never sure: ask before it is used.
String? guessFrom(String text, {required bool isOut, bool isCompany = false}) =>
    _meant(_accountsIn(text, isOut: isOut, isCompany: isCompany));

/// The same for what a bank wrote. Its own words around a name don't count, and money that was paid
/// in the currency of another country was most likely for a trip there. A business also has suppliers
/// abroad.
String? guessFor(
  BankText read, {
  required bool isOut,
  required String mainCurrency,
  bool isCompany = false,
}) {
  final BankText(:name, :typed, :paidIn, :fee, :isCut) = read;
  if (fee != null) return _feesAccount;
  return _meant({
    ..._accountsIn(name, isOut: isOut, isCut: isCut, isCompany: isCompany),
    if (typed != null) ..._accountsIn(typed, isOut: isOut, isCompany: isCompany),
    if (!isCompany && isOut && paidIn != mainCurrency && _onTrips.contains(paidIn))
      'Expenses:Travel',
  });
}

/// A fee is one whatever it was for, and so is cash.
String? _meant(Set<String> accounts) => accounts.contains(_feesAccount)
    ? _feesAccount
    : accounts.contains(cashAccount)
    ? cashAccount
    : accounts.singleOrNull;

/// If a bank [isCut] a name off, its last word can be the start of one.
Set<String> _accountsIn(
  String text, {
  required bool isOut,
  required bool isCompany,
  bool isCut = false,
}) {
  final phrases = switch ((isCompany, isOut)) {
    (false, true) => _phrases,
    (false, false) => _phrasesForIncome,
    (true, true) => _companyPhrases,
    (true, false) => _companyPhrasesForIncome,
  };
  final words = [for (final match in _wordOrNumber.allMatches(text.toLowerCase())) match[0]!];
  bool fits(String word, int at) {
    if (at >= words.length) return false;
    if (word == words[at]) return true;
    return isCut && at == words.length - 1 && words[at].length >= 5 && word.startsWith(words[at]);
  }

  final found = <String>{};
  for (var i = 0; i < words.length; i++) {
    for (final (phrase, account) in phrases[words[i]] ?? const <(List<String>, String)>[]) {
      if ([for (final (j, word) in phrase.indexed) fits(word, i + j)].contains(false)) continue;
      found.add(account);
      // The others in it mean nothing by themselves, as in “tax free”.
      i += phrase.length - 1;
      break;
    }
  }
  // Not the start of the country, which many names end with.
  if (found.isEmpty && isCut && words.isNotEmpty && !'singapore'.startsWith(words.last)) {
    for (final MapEntry(:key, :value) in phrases.entries) {
      if (!fits(key, words.length - 1)) continue;
      found.addAll([
        for (final (phrase, account) in value)
          if (phrase.length == 1) account,
      ]);
    }
  }
  return found;
}
