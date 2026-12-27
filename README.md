# YearsAgo

YearsAgo is an iPhone app that shows the photos from your Apple Photos library that you took on this day in earlier years. Everything happens on your iPhone: no account, no server, no tracking.

Website: https://yearsago.org

## Features

- Last year's photos one at a time, then on through every earlier year; each earlier year also as a grid.
- Videos and Live Photos.
- Then & Now: retake an old photo and combine the two side by side, stacked or as a wipe video.
- Share a photo, or a card with how many years ago it was, your own note and the place.
- A map of the places from this day.
- Leaves out screenshots, screen recordings and photos of documents, and folds near-identical photos into one.
- Favourites sync with Apple Photos.
- A reminder only on days with memories, and widgets for the Home Screen and Lock Screen.
- Slideshow with AirPlay.
- English, Dutch, German, French and Spanish; light and dark mode; four looks.

## Building

Requirements: Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen), iOS 26.

1. Set your team and bundle ID in `Site.xcconfig` (`YA_TEAM`, `YA_APP_ID`).
2. Run `xcodegen generate`.
3. Open `Yearsago.xcodeproj` and run the `Yearsago` scheme.

UI tests are in `Tests/UITests`. They expect the Simulator's photo library to hold sample photos dated on the current day in earlier years; `scripts/stamp-photo.swift` sets a photo's date and location.

The website in `website/` is built with [Astro](https://astro.build): `npm install` and `npm run build`.

## Licence

The code is available under the [MIT License](LICENSE).

The YearsAgo name, the app icons and the Ollie artwork are not covered by the licence. The sample photos in the website's screenshots come from Wikimedia Commons; see https://yearsago.org/credits/ for their authors and licences.
