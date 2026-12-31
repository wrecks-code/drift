# Third-party notices

Drift's own code is under the [GPL-3.0](LICENSE). This page names what comes from other projects,
file by file, and where the pictures and sounds are from. `drift lint` fails on a file with somebody else's
copyright line, on a file in a folder named lib and on a picture or sound that this page does not name.

Programs Drift only runs (Hyprland, Quickshell, the tools in [deps.json](deps.json)) are not part of it and
keep their own licences.

## Code

All of it is under the MIT licence, whose text is [below](#the-mit-licence).

| Work | Where | Copyright |
|---|---|---|
| [Astronomy Engine](https://github.com/cosinekitty/astronomy) 2.1.19 | `kit/services/lib/astronomy.js`, its licence in `kit/services/lib/astronomy.LICENSE` | © 2019-2023 Don Cross |
| [satellite.js](https://github.com/shashwatak/satellite-js) 5.0.0 | `kit/services/lib/satellite.js`, its licence in `kit/services/lib/satellite.LICENSE` | © 2013 Shashwat Kandadai, UCSC Jack Baskin School of Engineering |
| [DankMaterialShell](https://github.com/duxlabs-dev/dux-shell), now Dux Modular Shell | modelled on its services: `kit/services/audio.js`, `kit/services/brightness.js`, `kit/services/media.js`, `kit/services/notifications.js`, `kit/services/weather.js` | © 2025 Avenge Media LLC |
| [wlr-protocols](https://gitlab.freedesktop.org/wlroots/wlr-protocols) | `tests/showcase/wlr-virtual-pointer-unstable-v1.xml`, used by the tests only | © 2019 Josef Gajdusek |

## Pictures

- `docs/media/logo/`: Drift's logo, drawn for Drift, under Drift's licence.
- `parts/style/wallpaper.svg`: the wallpaper of a new install, drawn for Drift, under Drift's licence.
- `docs/media/showcase/`: recordings of Drift, over the photo below; `hero.webp` over
  [a photo by Luca Micheli](https://unsplash.com/photos/ruWkmt3nU58), [Unsplash License](https://unsplash.com/license).
  The app icons in them belong to their projects (mostly [Papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme)); none of them is in this repository.
- `tests/showcase/wallpaper.jpg`:
  [Morning Reflections at Lake McDonald](https://commons.wikimedia.org/wiki/File:Morning_Reflections_at_Lake_McDonald_(18750990873).jpg)
  by NPS / Jacob W. Frank, public domain, scaled and cropped.

## Data Drift fetches

None of it is in this repository. Every request Drift makes is in [docs/NETWORK.md](docs/NETWORK.md).

- Weather: [MET Norway](https://api.met.no/) and, when that fails, [Open-Meteo](https://open-meteo.com/), both
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Drift shows the values rounded and in one form for both.
- Places by name: Open-Meteo's geocoding, from [GeoNames](https://www.geonames.org/), CC BY 4.0.
- The space station's orbit: [CelesTrak](https://celestrak.org/).
- Wallpapers: [Wallhaven](https://wallhaven.cc/). Each picture belongs to whoever uploaded or made it.

## The MIT licence

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and
to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of
the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO
THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS
IN THE SOFTWARE.
