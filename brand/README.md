# Pursefolk brand

The reasoning is in [decision.html](decision.html).

| Folder | Contents |
|---|---|
| `logo/` | Main logo: `color` for light backgrounds, `reversed` for plum or dark, `black` and `white` for one colour |
| `business/` | Pursefolk Business logo, for the later business product |
| `mascot/` | Smiling purse, for household onboarding and empty screens only |
| `tokens/` | Light and dark colours as CSS and JSON |
| `icons/web/` | Favicons, touch icon, manifest, social card, avatar |
| `icons/ios/` | `AppIcon.appiconset`: copy into the Xcode asset catalog |
| `icons/android/` | Merge `res/` into the app module; `play-store-512.png` is for the listing |
| `icons/macos/`, `icons/windows/`, `icons/linux/` | `.icns`, `.ico`, and SVG plus hicolor theme PNGs |

## Website

Copy `icons/web/` to the site root, then add:

```html
<link rel="icon" href="/favicon.ico" sizes="any">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="manifest" href="/site.webmanifest">
<meta name="theme-color" content="#7a1f3d">
```

## Rules

- Leave a quarter of the mark's height clear on every side. Below 24px, use the favicon.
- Plum and white lead. Apricot is never text on white.
- Green means money in; red means overdue or an error. Always add a sign, word or icon.

The logos are outlines, so they need no font. Fraunces and Figtree are under the SIL Open Font License; see the `FONT-LICENSE` files.
