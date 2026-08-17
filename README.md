# Firefox Bookmarks Plugin for Noctalia

A Noctalia launcher provider plugin to search and open your Firefox browser bookmarks directly from Noctalia launcher using `/b`.

## Features
- **Fast Search**: `/b <query>` fuzzy-searches bookmark titles and URLs.
- **Refresh Command**: `/b refresh` re-indexes bookmarks from your Firefox database on demand.
- **Zero Lock Issues**: Queries SQLite in immutable mode so database locks from running Firefox instances never block reading.

## Installation / Development

To use this plugin in Noctalia:

```sh
noctalia msg plugins source add dev path ~/workspace/noctalia-pluggins
noctalia msg plugins enable kaze/firefox-bookmarks
```

## Usage

- Type `/b` in the Noctalia launcher to browse all bookmarks.
- Type `/b youtube` or `/b maps` to filter bookmarks.
- Type `/b refresh` and press Enter to reload bookmarks from Firefox.
