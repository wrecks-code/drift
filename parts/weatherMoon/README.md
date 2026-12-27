# Weather & Moon

Reference for `parts/weatherMoon/`

The bar widget for the temperature and the moon, with one popout that holds the weather above and the sky below.

- **Pill:** `WeatherPill.qml` draws a weather icon (`WeatherIcon.qml`, kind from the weather code, day or night) and the temperature in a `BarDetail`, so `display` folds the number away. `tempMode` shows the measured temperature, the "feels like" one or nothing; `shortUnit` writes "4°" instead of "4 °C" (or °F, from Region & Location). On a clear night with the moon above the horizon the moon takes the icon's place (`moonReplacesWeather`, drawn by `MoonDisc.qml`; Material has no moon phases), with its illumination beside it when `moonPercent` is on. The satellite icon (`SkyIcon.qml`) appears 15 minutes before a visible ISS pass (`issEnabled`). Without current weather (none yet, a failed fetch, a copy older than two refreshes) the icon is quiet and the temperature left out. No wheel, no middle click.
- **Popout:** `Popout.qml` is the weather: now (temperature, feels like, wind, humidity), every second hour for six slots and the next six days. Without a location it says why, with a way to Region & Location (`openRegion`); a failed or old fetch shows a `SourceProblem` line. `SkyPopout.qml` is below a divider: the moon's name, illumination, rise and set, and "In the sky tonight". The heading refreshes the weather.
- **Tonight** (`tonight.js`): up to four rows of what the naked eye can see from here, only if the forecast is clear (or partly cloudy) at that hour: bright planets, ISS passes, and, when close, meteor shower peaks, eclipses and a supermoon. The window runs to midnight, after midnight until 06:00; times use the bar's time format.

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract). Notes on `SourceProblem`: [KIT.md](../../docs/KIT.md).

## Settings

- **Migrations:** `issLeadMinutes` is gone (fixed at 15).

## Files and units

The weather comes from `kit/services/Weather` (MET Norway first, Open-Meteo if that fails; polled every 30 min while a widget holds it; the last answer is cached in `~/.cache/drift/weather.json`); the moon, sun and ISS maths from `kit/services/sky.js`, the ISS orbit from `IssOrbit` (pass times from celestrak.org, only while `issEnabled`).

The place is the one of Region & Location, or found from the internet address if that is switched on there. Without a place nothing is downloaded: the pill is quiet, the weather's popout asks for a place, the moon shows its phase without rise and set.

`WeatherMoon.qml` holds the data for the pill and both popout parts.

## Tests

Tests: `tests/unit/tonight.test.mjs` (`tonight.js`), `tests/unit/sky.test.mjs` (`kit/services/sky.js`), and the pill, the data and the sky in `tests/qml/barhost/shell.qml` ("weather & moon").
