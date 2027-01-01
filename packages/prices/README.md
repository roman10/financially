# Prices

What everything in a ledger is worth, and where that is known from: currencies, shares, a home, a coin.

## Two libraries

| | |
| --- | --- |
| `prices.dart` | Finds the price of something on a day. Never online |
| `sources.dart` | Fetches prices. Only the app imports it |

## How a price is found

`Prices.of(ledger)` has all of them, whichever way they came in:

| Origin | Where it is kept | Synced |
| --- | --- | --- |
| Typed by a person | A Beancount `price` entry | Yes, and it can be undone |
| On a statement | Worked out again from the file | With the file |
| Fetched | `Ledger.local`, beside the log of changes | No, each device fetches its own |
| What was paid or received in a trade | The transaction | Yes |

The price nearest before the day counts, also through other currencies: a new price in dollars with a
new rate counts before an old one in Singapore dollars. Only money can be a step in between. On the same day, what a person typed counts
before a statement, that before what was fetched, and a trade last.

What something is, and where its price can be fetched, is metadata of its Beancount `commodity`:

    2030-03-03 commodity ACME
      type: "share"
      price: "USD:twelvedata/ACME:NYSE"

A fetched price is kept with that text, and only counts while the ledger still says it.

## Add to it

| To add | Do this | What doesn’t change |
| --- | --- | --- |
| A source of rates | A class that implements `PriceSource`, and its place in the list that the app gives to `PriceFetcher` | The lookup, the ledger, the screens |
| A source that needs a person’s own key | The same, and a `KeyedSource` in `keyedSources` | The same: the screen shows a field for its key by itself |
| A guess of what something is worth | A class that implements `ValueGuide`, and a form in the app that asks what it has to know, as `FlatForm` does | The lookup and the ledger. Nothing is saved until a person says so |
| A kind of asset | A value of `AssetKind`, with its account and how long its price is good for. It is under Investments in the overview unless `_kindOf` in `views` says otherwise | The lookup and the sources |

A source only gets codes and days, never how much somebody has. It throws a `SourceException` with the
end of a sentence for the person, with `isWait` if it is worth asking again soon. Nothing asks a source of shares
without a key yet: the app only names those in `keyedSources` as places to follow a share.

The `id` of a source is in people’s ledgers, so it can never change.

## What is there

| Source | For | Key | Sees |
| --- | --- | --- | --- |
| Frankfurter | Rates of central banks, daily | No | The same currencies for everybody, and since which year |
| Currency API | Rates if that one fails, and more currencies. From March 2024, one a month | No | Which day |
| Twelve Data | Shares and funds | The person’s own | The ticker and since which year |
| Sales of the HDB (data.gov.sg) | What a flat could be worth. Only when somebody asks | No | The town and the type of the flat |

All of them see the address of the internet connection, as every website does. A person’s key goes
only into a header of requests to the source it is for. It is never in the ledger, an address or a log.
