# Region & Location

Reference for `parts/region/`.

A settings page only (`kind` `page`, `host` `settings`): no service, no surface, no files written.

## Settings

It holds what several parts share, stored as `driftRegion` in `settings.json` (`defaults.js`): `autoLocation`, `latitude`, `longitude`, `elevation`, `place`, `fahrenheit`, `windUnit`, `holidays`, `dateLanguage`, `timeFormat`.

**The place.** Coordinates win. Without them, "Find my location automatically" (`autoLocation`) finds the place from the internet address (`Weather.autoCoords`, a VPN can move it; the lookup and its cache `~/.cache/drift/location.json` are `bin/drift_lib/location.py`). With that off there is no place (`Weather.noPlace`): nothing is looked up, no weather and no ISS orbit is downloaded, the weather pill is quiet, its popout asks for a place, and the night light keeps its fixed times. Switching it on drops the place picked; picking a place switches it off. Every request, and what is sent: [docs/NETWORK.md](../../docs/NETWORK.md).

"Find a place" looks a town up by name (`PlaceSearch.qml`, `places.js`): Open-Meteo's geocoding, the service that already stands in for the weather, asked only for what is typed there. A pick stores the coordinates and `place`, the name with its coordinates ("Munich, Bavaria, Germany (48.13743, 11.57549)"); the page shows the name while those are still the ones in use. Coordinates typed by hand are under Advanced.

**Who reads it**

- `kit/services/ServiceSettings.qml` reads `driftRegion` through the link `kit/services/region-defaults.js` (`links` in `parts/style/part.json`): location, elevation, units and holidays for the weather, moon and ISS times, and the calendar.
- `parts/nightLight/drift-night-light` reads the coordinates for the sunset schedule ([parts/nightLight](../nightLight/README.md)).
- `kit/qs/DriftSettings.qml` exposes `dateLocale` (from `dates.js`, link `kit/qs/region-dates.js`; "Language of dates") and `timeFormat`. Times of day are written only by `kit/bar/clock.js` (`TIME_FORMAT_ALLOWED` in `bin/drift_lib/lint.py` holds that).
- `parts/idle/apply.py` takes the time format and date language for the lock screen (`READS`).
- `parts/date/Popout.qml` marks holidays with `holidays.js`.

**Wind.** `windUnit` is `temperature` (the default: km/h with °C, mph with °F), `kmh`, `mph` or `ms`. The conversion is `wind()` in `kit/bar/units.js`; the weather popout shows it.

**Holidays.** `holidays.js` computes the public holidays of 17 countries from rules, one table per country (`data`; the header says how a day is written); nothing is fetched. The value is `system`, `off`, a country (`DE`: the days the whole country has) or a part of one (`DE-BY`, ISO 3166-2: the German states, the Swiss cantons, the Spanish communities with Ceuta and Melilla, the Australian states and territories, eight Canadian provinces, and England and Wales, Scotland and Northern Ireland). `system` resolves to the locale's country, to `off` where there is no list. A new country is a new entry in `choices` and `data`, with its dates for two years from an official source in `tests/unit/holidays.test.mjs`.

What the lists hold on purpose:

- The days of the law, not the eves most people have off (Midsummer Eve in Sweden and Finland).
- Where the parts of a country differ and are not offered, only the days all of them have (French Alsace-Moselle), which the page says.
- **Swiss cantons:** the days that count as a Sunday under labour law (the list of the State Secretariat for Economic Affairs, SECO). Where a canton's districts or communes differ (Aargau, Fribourg, Solothurn) only the days all of them have, which the page says.
- **Australian states and territories:** not the evenings that are a part-day holiday (Christmas Eve, New Year's Eve) nor the days of one region (show days, cup days outside Melbourne's). Two days are set anew each year and wait for their date: the Friday before the AFL Grand Final in Victoria, and Show Day in Western Australia, new in 2028 with three days that move then (Public and Bank Holiday Amendment Act 2026). New South Wales has the Monday after an Anzac Day on a weekend for 2026 and 2027 only.
- **Canadian provinces:** the days their own employment law names, so fewer federal ones than the country (`without`). Offered are the eight whose lists could be read at the source; Quebec, New Brunswick and the three territories are missing.
- **Spanish communities:** they settle their list every October for the next year (Boletín Oficial del Estado, "relación de fiestas laborales"). What a community has every year is a rule; what it adds or moves for one year has that year (`years`), 2024 to 2027 so far. Each October the next year goes in, in the rules and in the test. Days of one island, one valley (Aran) or one town are left out.
- A day off for a weekend is listed beside the day itself: "(substitute day)" in the United Kingdom, "(observed)" in the United States (the Friday before or the Monday after, as for federal offices) and Australia. In Canada, Belgium, Ireland and Poland the employer chooses another day, so none is shown; in Spain the community does, so only its own list shows it.
- Rules that changed keep the year (`from`, `until`): St Francis' Day in Italy from 2026, Christmas Eve in Poland from 2025, no Great Prayer Day in Denmark since 2024. Germany's rules and the Swiss cantons' are today's for every year.

`PlaceRows.qml` holds the rows under the switch (what was found, the place picked, the search); the settings app's welcome page shows the same ones.

## Tests

**Tests:** `tests/unit/test_region.py`, `tests/unit/test_network.py` and the `barhost` suite (without a place nothing is asked), `tests/unit/region.test.mjs` (the place search), `tests/unit/holidays.test.mjs` (holidays), `tests/unit/units.test.mjs` (the wind's units); `tests/qml/settingsapp/shell.qml` checks the page (the holidays rows, picking a place).

## Decisions

**Where the values come from.** Everything moved here from other parts' stores, which `migrations` in `part.json` do: the coordinates from Weather & Moon and Night Light, `useFahrenheit` and the holidays and time format from Services, Date and Time. `holidays` is pinned to `DE` for older stores; the German states were stored without the country (`BY`) before there were others.

**The lookup is a choice:** off on a new install, since it tells a third party where the machine is before anyone was asked. Installs from before relied on it, so a `pin` step keeps it on there. `tests/unit/test_region.py` runs the steps on an old store.
