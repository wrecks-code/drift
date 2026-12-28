// Unit tests for parts/region/holidays.js: every country's days in two years against a published
// list. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/region/holidays.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.X = { data, choices, regionsOf, countryOf, known, about, easter, list, name, next, resolve };", ctx);
const Hol = ctx.X;
const day = d => `${d.getMonth() + 1}-${d.getDate()}`;
const iso = d => `${d.getFullYear()}-${day(d)}`;
const days = (year, region) => Hol.list(year, region).map(h => day(h.date)).join(" ");

// [region, year, the days]. A day that falls on a weekend is listed beside its substitute, also
// where the official list gives only the substitute (gov.uk, opm.gov).
const PUBLISHED = {
    // WKO, advantageaustria.org "Gesetzliche Feiertage in Österreich"
    "Austria": [
        ["AT", 2026, "1-1 1-6 4-6 5-1 5-14 5-25 6-4 8-15 10-26 11-1 12-8 12-25 12-26"],
        ["AT", 2027, "1-1 1-6 3-29 5-1 5-6 5-17 5-27 8-15 10-26 11-1 12-8 12-25 12-26"]
    ],
    // The lists of four states for 2026 and 2027, the days all four have: qld.gov.au "Public
    // holidays", safework.sa.gov.au, wa.gov.au "Public holidays in Western Australia", nsw.gov.au.
    // Left to the states: Easter Saturday and Sunday, King's Birthday, Labour Day, and Anzac Day on a
    // weekend (Western Australia adds the Monday, Queensland moves a Sunday's, South Australia neither).
    // The states and territories, copied from their own lists: those four, act.gov.au,
    // nt.gov.au/nt-public-holidays, worksafe.tas.gov.au and business.vic.gov.au. Without the evenings
    // that are a part-day holiday and the days of one region
    "Australia": [
        ["AU", 2026, "1-1 1-26 4-3 4-6 4-25 12-25 12-26 12-28"],
        ["AU", 2027, "1-1 1-26 3-26 3-29 4-25 12-25 12-26 12-27 12-28"],
        ["AU-ACT", 2026, "1-1 1-26 3-9 4-3 4-4 4-5 4-6 4-25 4-27 6-1 6-8 10-5 12-25 12-26 12-28"],
        ["AU-ACT", 2027, "1-1 1-26 3-8 3-26 3-27 3-28 3-29 4-25 4-26 5-31 6-14 10-4 12-25 12-26 12-27 12-28"],
        ["AU-NSW", 2026, "1-1 1-26 4-3 4-4 4-5 4-6 4-25 4-27 6-8 10-5 12-25 12-26 12-28"],
        ["AU-NSW", 2027, "1-1 1-26 3-26 3-27 3-28 3-29 4-25 4-26 6-14 10-4 12-25 12-26 12-27 12-28"],
        ["AU-NT", 2026, "1-1 1-26 4-3 4-4 4-5 4-6 4-25 5-4 6-8 8-3 12-25 12-26 12-28"],
        ["AU-NT", 2027, "1-1 1-26 3-26 3-27 3-28 3-29 4-25 4-26 5-3 6-14 8-2 12-25 12-26 12-27 12-28"],
        ["AU-QLD", 2026, "1-1 1-26 4-3 4-4 4-5 4-6 4-25 5-4 10-5 12-25 12-26 12-28"],
        ["AU-QLD", 2027, "1-1 1-26 3-26 3-27 3-28 3-29 4-25 4-26 5-3 10-4 12-25 12-26 12-27 12-28"],
        ["AU-QLD", 2028, "1-1 1-3 1-26 4-14 4-15 4-16 4-17 4-25 5-1 10-2 12-25 12-26"],
        ["AU-SA", 2026, "1-1 1-26 3-9 4-3 4-4 4-5 4-6 4-25 6-8 10-5 12-25 12-26 12-28"],
        ["AU-SA", 2027, "1-1 1-26 3-8 3-26 3-27 3-28 3-29 4-25 6-14 10-4 12-25 12-26 12-27 12-28"],
        ["AU-TAS", 2026, "1-1 1-26 3-9 4-3 4-6 4-25 6-8 12-25 12-26 12-28"],
        ["AU-TAS", 2027, "1-1 1-26 3-8 3-26 3-28 3-29 4-25 6-14 12-25 12-26 12-27 12-28"],
        ["AU-VIC", 2026, "1-1 1-26 3-9 4-3 4-4 4-5 4-6 4-25 6-8 9-25 11-3 12-25 12-26 12-28"],
        ["AU-VIC", 2027, "1-1 1-26 3-8 3-26 3-27 3-28 3-29 4-25 6-14 11-2 12-25 12-26 12-27 12-28"],
        ["AU-WA", 2026, "1-1 1-26 3-2 4-3 4-5 4-6 4-25 4-27 6-1 9-28 12-25 12-26 12-28"],
        ["AU-WA", 2027, "1-1 1-26 3-1 3-26 3-28 3-29 4-25 4-26 6-7 9-27 12-25 12-26 12-27 12-28"],
        // Without Show Day, new in 2028: its date waits for the proclamation
        ["AU-WA", 2028, "1-1 1-3 1-26 3-13 4-14 4-15 4-16 4-17 4-25 6-12 11-13 12-25 12-26"],
        ["AU-WA", 2029, "1-1 1-26 3-19 3-30 3-31 4-1 4-2 4-25 6-11 11-12 12-25 12-26"]
    ],
    // Royal Observatory of Belgium, robinfo.oma.be "Belgian holidays"; its Easter Sunday and Whit
    // Sunday are none of the ten days of the law
    "Belgium": [
        ["BE", 2026, "1-1 4-6 5-1 5-14 5-25 7-21 8-15 11-1 11-11 12-25"],
        ["BE", 2027, "1-1 3-29 5-1 5-6 5-17 7-21 8-15 11-1 11-11 12-25"]
    ],
    // canada.ca "Annual vacations and general holidays for employees working for federally regulated
    // employers" (the ten days) and "Public holidays" of the Revenue Agency (the dates of 2026; there is no
    // list for 2027 yet, so that year is the same rules). The provinces, the days their employment law
    // names: alberta.ca, gov.bc.ca and saskatchewan.ca with the dates of both years; gov.mb.ca,
    // ontario.ca, princeedwardisland.ca, novascotia.ca (with its Remembrance Day Act) and assembly.nl.ca
    // (Labour Standards Act, section 14) name the days
    "Canada": [
        ["CA", 2026, "1-1 4-3 5-18 7-1 9-7 9-30 10-12 11-11 12-25 12-26"],
        ["CA", 2027, "1-1 3-26 5-24 7-1 9-6 9-30 10-11 11-11 12-25 12-26"],
        ["CA-AB", 2026, "1-1 2-16 4-3 5-18 7-1 9-7 10-12 11-11 12-25"],
        ["CA-AB", 2027, "1-1 2-15 3-26 5-24 7-1 9-6 10-11 11-11 12-25"],
        ["CA-AB", 2028, "1-1 2-21 4-14 5-22 7-1 9-4 10-9 11-11 12-25"],
        ["CA-BC", 2026, "1-1 2-16 4-3 5-18 7-1 8-3 9-7 9-30 10-12 11-11 12-25"],
        ["CA-BC", 2027, "1-1 2-15 3-26 5-24 7-1 8-2 9-6 9-30 10-11 11-11 12-25"],
        ["CA-MB", 2026, "1-1 2-16 4-3 5-18 7-1 9-7 9-30 10-12 12-25"],
        ["CA-MB", 2027, "1-1 2-15 3-26 5-24 7-1 9-6 9-30 10-11 12-25"],
        ["CA-NL", 2026, "1-1 4-3 7-1 9-7 11-11 12-25"],
        ["CA-NL", 2027, "1-1 3-26 7-1 9-6 11-11 12-25"],
        ["CA-NS", 2026, "1-1 2-16 4-3 7-1 9-7 11-11 12-25"],
        ["CA-NS", 2027, "1-1 2-15 3-26 7-1 9-6 11-11 12-25"],
        ["CA-ON", 2026, "1-1 2-16 4-3 5-18 7-1 9-7 10-12 12-25 12-26"],
        ["CA-ON", 2027, "1-1 2-15 3-26 5-24 7-1 9-6 10-11 12-25 12-26"],
        ["CA-PE", 2026, "1-1 2-16 4-3 7-1 9-7 9-30 11-11 12-25"],
        ["CA-PE", 2027, "1-1 2-15 3-26 7-1 9-6 9-30 11-11 12-25"],
        ["CA-SK", 2026, "1-1 2-16 4-3 5-18 7-1 8-3 9-7 10-12 11-11 12-25"],
        ["CA-SK", 2027, "1-1 2-15 3-26 5-24 7-1 8-2 9-6 10-11 11-11 12-25"]
    ],
    // nationalbanken.dk "Bank holidays" (2026 and 2027, without the two Sundays and the bank's own closing
    // days); retsinformation.dk, BEK 270 of 2023: Great Prayer Day ended with 2023 (5 May)
    "Denmark": [
        ["DK", 2023, "1-1 4-6 4-7 4-9 4-10 5-5 5-18 5-28 5-29 12-25 12-26"],
        ["DK", 2026, "1-1 4-2 4-3 4-5 4-6 5-14 5-24 5-25 12-25 12-26"],
        ["DK", 2027, "1-1 3-25 3-26 3-28 3-29 5-6 5-16 5-17 12-25 12-26"]
    ],
    // University of Helsinki, almanakka.helsinki.fi "Flagging and public holidays" (the rules) and
    // its release on 2027
    "Finland": [
        ["FI", 2026, "1-1 1-6 4-3 4-5 4-6 5-1 5-14 5-24 6-20 10-31 12-6 12-25 12-26"],
        ["FI", 2027, "1-1 1-6 3-26 3-28 3-29 5-1 5-6 5-16 6-26 11-6 12-6 12-25 12-26"]
    ],
    // service-public.gouv.fr/particuliers/vosdroits/F2405
    "France": [
        ["FR", 2026, "1-1 4-6 5-1 5-8 5-14 5-25 7-14 8-15 11-1 11-11 12-25"],
        ["FR", 2027, "1-1 3-29 5-1 5-6 5-8 5-17 7-14 8-15 11-1 11-11 12-25"]
    ],
    // workplacerelations.ie "Public holidays"
    "Ireland": [
        ["IE", 2026, "1-1 2-2 3-17 4-6 5-4 6-1 8-3 10-26 12-25 12-26"],
        ["IE", 2027, "1-1 2-1 3-17 3-29 5-3 6-7 8-2 10-25 12-25 12-26"]
    ],
    // Law 260/1949 as changed by law 151/2025 (normattiva.it): St Francis' Day from 2026
    "Italy": [
        ["IT", 2025, "1-1 1-6 4-20 4-21 4-25 5-1 6-2 8-15 11-1 12-8 12-25 12-26"],
        ["IT", 2026, "1-1 1-6 4-5 4-6 4-25 5-1 6-2 8-15 10-4 11-1 12-8 12-25 12-26"]
    ],
    // rijksoverheid.nl "Officiële feestdagen"; 27 April 2025 was a Sunday
    "Netherlands": [
        ["NL", 2026, "1-1 4-3 4-5 4-6 4-27 5-5 5-14 5-24 5-25 12-25 12-26"],
        ["NL", 2027, "1-1 3-26 3-28 3-29 4-27 5-5 5-6 5-16 5-17 12-25 12-26"]
    ],
    // lovdata.no: the acts of 1995-02-24 no. 12 and 1947-04-26 no. 1 (the rules); in 2027 Whit Monday
    // is on Constitution Day
    "Norway": [
        ["NO", 2026, "1-1 4-2 4-3 4-5 4-6 5-1 5-14 5-17 5-24 5-25 12-25 12-26"],
        ["NO", 2027, "1-1 3-25 3-26 3-28 3-29 5-1 5-6 5-16 5-17 5-17 12-25 12-26"]
    ],
    // pit.pl "Dni wolne od pracy"; Christmas Eve since 2025
    "Poland": [
        ["PL", 2024, "1-1 1-6 3-31 4-1 5-1 5-3 5-19 5-30 8-15 11-1 11-11 12-25 12-26"],
        ["PL", 2026, "1-1 1-6 4-5 4-6 5-1 5-3 5-24 6-4 8-15 11-1 11-11 12-24 12-25 12-26"],
        ["PL", 2027, "1-1 1-6 3-28 3-29 5-1 5-3 5-16 5-27 8-15 11-1 11-11 12-24 12-25 12-26"]
    ],
    // boe.es: BOE-A-2024-21316 (2025) and the resolution of 8 October 2026 (2027), the national
    // days; both leave out one on a Sunday (12 October 2025, 15 August 2027). The communities: the
    // tables of BOE-A-2025-21667 (2026) and BOE-A-2026-21254 (2027), with the days on a Sunday added
    "Spain": [
        ["ES", 2025, "1-1 1-6 4-18 5-1 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES", 2027, "1-1 1-6 3-26 5-1 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-AN", 2026, "1-1 1-6 2-28 4-2 4-3 5-1 8-15 10-12 11-1 11-2 12-6 12-7 12-8 12-25"],
        ["ES-AN", 2027, "1-1 1-6 2-28 3-1 3-25 3-26 5-1 8-15 8-16 10-12 11-1 12-6 12-8 12-25"],
        ["ES-AR", 2026, "1-1 1-6 4-2 4-3 4-23 5-1 8-15 10-12 11-1 11-2 12-6 12-7 12-8 12-25"],
        ["ES-AR", 2027, "1-1 1-6 3-25 3-26 4-23 5-1 8-15 8-16 10-12 11-1 12-6 12-8 12-25"],
        ["ES-AS", 2026, "1-1 1-6 4-2 4-3 5-1 8-15 9-8 10-12 11-1 11-2 12-6 12-7 12-8 12-25"],
        ["ES-AS", 2027, "1-1 1-6 3-25 3-26 5-1 8-15 8-16 9-8 10-12 11-1 12-6 12-8 12-25"],
        ["ES-CB", 2026, "1-1 1-6 4-2 4-3 5-1 7-28 8-15 9-15 10-12 11-1 12-6 12-7 12-8 12-25"],
        ["ES-CB", 2027, "1-1 1-6 3-25 3-26 5-1 7-28 8-15 9-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-CE", 2026, "1-1 1-6 4-2 4-3 5-1 5-27 8-5 8-15 9-2 10-12 11-1 12-6 12-8 12-25"],
        ["ES-CE", 2027, "1-1 1-6 3-25 3-26 5-1 5-17 8-5 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-CL", 2026, "1-1 1-6 4-2 4-3 4-23 5-1 8-15 10-12 11-1 11-2 12-6 12-7 12-8 12-25"],
        ["ES-CL", 2027, "1-1 1-6 3-25 3-26 4-23 5-1 8-15 8-16 10-12 11-1 12-6 12-8 12-25"],
        ["ES-CM", 2026, "1-1 1-6 4-2 4-3 4-6 5-1 5-31 6-4 8-15 10-12 11-1 11-2 12-6 12-8 12-25"],
        ["ES-CM", 2027, "1-1 1-6 3-25 3-26 5-1 5-27 5-31 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-CN", 2026, "1-1 1-6 4-2 4-3 5-1 5-30 8-15 10-12 11-1 11-2 12-6 12-8 12-25"],
        ["ES-CN", 2027, "1-1 1-6 3-25 3-26 5-1 5-30 8-15 8-16 10-12 11-1 12-6 12-8 12-25"],
        ["ES-CT", 2026, "1-1 1-6 4-3 4-6 5-1 6-24 8-15 9-11 10-12 11-1 12-6 12-8 12-25 12-26"],
        ["ES-CT", 2027, "1-1 1-6 3-26 3-29 5-1 6-24 8-15 9-11 10-12 11-1 12-6 12-8 12-25 12-26"],
        ["ES-EX", 2026, "1-1 1-6 4-2 4-3 5-1 8-15 9-8 10-12 11-1 11-2 12-6 12-7 12-8 12-25"],
        ["ES-EX", 2027, "1-1 1-6 3-25 3-26 5-1 8-15 9-8 10-11 10-12 11-1 12-6 12-8 12-25"],
        ["ES-GA", 2026, "1-1 1-6 3-19 4-2 4-3 5-1 5-17 6-24 7-25 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-GA", 2027, "1-1 1-6 3-19 3-25 3-26 5-1 5-17 7-25 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-IB", 2026, "1-1 1-6 3-1 3-2 4-2 4-3 4-6 5-1 8-15 10-12 11-1 12-6 12-8 12-25 12-26"],
        ["ES-IB", 2027, "1-1 1-6 3-1 3-25 3-26 3-29 5-1 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-MC", 2026, "1-1 1-6 3-19 4-2 4-3 5-1 6-9 8-15 10-12 11-1 12-6 12-7 12-8 12-25"],
        ["ES-MC", 2027, "1-1 1-6 3-19 3-25 3-26 5-1 6-9 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-MD", 2026, "1-1 1-6 4-2 4-3 5-1 5-2 8-15 10-12 11-1 11-2 12-6 12-7 12-8 12-25"],
        ["ES-MD", 2027, "1-1 1-6 3-19 3-25 3-26 5-1 5-2 8-15 8-16 10-12 11-1 12-6 12-8 12-25"],
        ["ES-ML", 2026, "1-1 1-6 3-20 4-2 4-3 5-1 5-27 8-15 10-12 11-1 12-6 12-7 12-8 12-25"],
        ["ES-ML", 2027, "1-1 1-6 3-10 3-25 3-26 5-1 5-17 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-NC", 2026, "1-1 1-6 3-19 4-2 4-3 4-6 5-1 8-15 10-12 11-1 11-2 12-6 12-8 12-25"],
        ["ES-NC", 2027, "1-1 1-6 3-19 3-25 3-26 3-29 5-1 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-PV", 2026, "1-1 1-6 3-19 4-2 4-3 4-6 5-1 7-25 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-PV", 2027, "1-1 1-6 3-25 3-26 3-29 5-1 7-25 8-15 10-7 10-12 11-1 12-6 12-8 12-25"],
        ["ES-RI", 2026, "1-1 1-6 4-2 4-3 4-6 5-1 6-9 8-15 10-12 11-1 12-6 12-7 12-8 12-25"],
        ["ES-RI", 2027, "1-1 1-6 3-25 3-26 3-29 5-1 6-9 8-15 10-12 11-1 12-6 12-8 12-25"],
        ["ES-VC", 2026, "1-1 1-6 3-19 4-3 4-6 5-1 6-24 8-15 10-9 10-12 11-1 12-6 12-8 12-25"],
        ["ES-VC", 2027, "1-1 1-6 3-19 3-26 3-29 5-1 8-15 10-9 10-12 11-1 12-6 12-8 12-25"]
    ],
    // riksdagen.se, law 1989:253 (the rules); 2027 dates: thelocal.se
    "Sweden": [
        ["SE", 2026, "1-1 1-6 4-3 4-5 4-6 5-1 5-14 5-24 6-6 6-20 10-31 12-25 12-26"],
        ["SE", 2027, "1-1 1-6 3-26 3-28 3-29 5-1 5-6 5-16 6-6 6-26 11-6 12-25 12-26"]
    ],
    // Federal Office of Justice and SECO: 1 August by federal law, New Year's Day, Ascension Day and
    // Christmas Day in every canton. The cantons: seco.admin.ch, "Anhang Feiertage Schweiz" (as of 12
    // December 2024), the days that count as a Sunday, with its notes on Aargau, both Appenzells, Fribourg,
    // Neuchâtel and Solothurn; ge.ch "Jours fériés officiels" for the Geneva Fast
    "Switzerland": [
        ["CH", 2026, "1-1 5-14 8-1 12-25"],
        ["CH", 2027, "1-1 5-6 8-1 12-25"],
        ["CH-AG", 2026, "1-1 4-3 5-14 8-1 12-25"],
        ["CH-AG", 2027, "1-1 3-26 5-6 8-1 12-25"],
        ["CH-AI", 2026, "1-1 4-3 4-6 5-14 5-25 6-4 8-1 12-25"],
        ["CH-AI", 2027, "1-1 3-26 3-29 5-6 5-17 5-27 8-1 12-25 12-26"],
        ["CH-AR", 2026, "1-1 4-3 4-6 5-14 5-25 8-1 12-25"],
        ["CH-AR", 2027, "1-1 3-26 3-29 5-6 5-17 8-1 12-25 12-26"],
        ["CH-BE", 2026, "1-1 1-2 4-3 4-6 5-14 5-25 8-1 12-25 12-26"],
        ["CH-BE", 2027, "1-1 1-2 3-26 3-29 5-6 5-17 8-1 12-25 12-26"],
        ["CH-BL", 2026, "1-1 4-3 4-6 5-1 5-14 5-25 8-1 12-25 12-26"],
        ["CH-BL", 2027, "1-1 3-26 3-29 5-1 5-6 5-17 8-1 12-25 12-26"],
        ["CH-BS", 2026, "1-1 4-3 4-6 5-1 5-14 5-25 8-1 12-25 12-26"],
        ["CH-BS", 2027, "1-1 3-26 3-29 5-1 5-6 5-17 8-1 12-25 12-26"],
        ["CH-FR", 2026, "1-1 4-3 5-14 8-1 12-25"],
        ["CH-FR", 2027, "1-1 3-26 5-6 8-1 12-25"],
        ["CH-GE", 2026, "1-1 4-3 4-6 5-14 5-25 8-1 9-10 12-25 12-31"],
        ["CH-GE", 2027, "1-1 3-26 3-29 5-6 5-17 8-1 9-9 12-25 12-31"],
        ["CH-GL", 2026, "1-1 4-3 4-6 4-9 5-14 8-1 11-1 12-25 12-26"],
        ["CH-GL", 2027, "1-1 3-26 3-29 4-1 5-6 8-1 11-1 12-25 12-26"],
        ["CH-GR", 2026, "1-1 4-3 4-6 5-14 5-25 8-1 12-25 12-26"],
        ["CH-GR", 2027, "1-1 3-26 3-29 5-6 5-17 8-1 12-25 12-26"],
        ["CH-JU", 2026, "1-1 4-3 4-6 5-1 5-14 5-25 6-4 8-1 12-25"],
        ["CH-JU", 2027, "1-1 3-26 3-29 5-1 5-6 5-17 5-27 8-1 12-25"],
        ["CH-LU", 2026, "1-1 4-3 5-14 6-4 8-1 8-15 11-1 12-25 12-26"],
        ["CH-LU", 2027, "1-1 3-26 5-6 5-27 8-1 8-15 11-1 12-25 12-26"],
        ["CH-NE", 2026, "1-1 3-1 4-3 5-1 5-14 8-1 12-25"],
        ["CH-NE", 2027, "1-1 3-1 3-26 5-1 5-6 8-1 12-25"],
        ["CH-NW", 2026, "1-1 4-3 5-14 6-4 8-1 8-15 11-1 12-8 12-25"],
        ["CH-NW", 2027, "1-1 3-26 5-6 5-27 8-1 8-15 11-1 12-8 12-25"],
        ["CH-OW", 2026, "1-1 4-3 5-14 6-4 8-1 8-15 11-1 12-8 12-25"],
        ["CH-OW", 2027, "1-1 3-26 5-6 5-27 8-1 8-15 11-1 12-8 12-25"],
        ["CH-SG", 2026, "1-1 4-3 4-6 5-14 5-25 8-1 11-1 12-25 12-26"],
        ["CH-SG", 2027, "1-1 3-26 3-29 5-6 5-17 8-1 11-1 12-25 12-26"],
        ["CH-SH", 2026, "1-1 4-3 4-6 5-1 5-14 5-25 8-1 12-25 12-26"],
        ["CH-SH", 2027, "1-1 3-26 3-29 5-1 5-6 5-17 8-1 12-25 12-26"],
        ["CH-SO", 2026, "1-1 4-3 5-1 5-14 8-1 12-25"],
        ["CH-SO", 2027, "1-1 3-26 5-1 5-6 8-1 12-25"],
        ["CH-SZ", 2026, "1-1 3-19 4-3 5-14 6-4 8-1 8-15 11-1 12-25"],
        ["CH-SZ", 2027, "1-1 3-19 3-26 5-6 5-27 8-1 8-15 11-1 12-25"],
        ["CH-TG", 2026, "1-1 1-2 4-3 4-6 5-14 5-25 8-1 12-25 12-26"],
        ["CH-TG", 2027, "1-1 1-2 3-26 3-29 5-6 5-17 8-1 12-25 12-26"],
        ["CH-TI", 2026, "1-1 1-6 4-6 5-14 8-1 8-15 11-1 12-25 12-26"],
        ["CH-TI", 2027, "1-1 1-6 3-29 5-6 8-1 8-15 11-1 12-25 12-26"],
        ["CH-UR", 2026, "1-1 4-3 5-14 6-4 8-1 8-15 11-1 12-8 12-25"],
        ["CH-UR", 2027, "1-1 3-26 5-6 5-27 8-1 8-15 11-1 12-8 12-25"],
        ["CH-VD", 2026, "1-1 1-2 4-3 4-6 5-14 5-25 8-1 9-21 12-25"],
        ["CH-VD", 2027, "1-1 1-2 3-26 3-29 5-6 5-17 8-1 9-20 12-25"],
        ["CH-VS", 2026, "1-1 3-19 5-14 6-4 8-1 8-15 11-1 12-8 12-25"],
        ["CH-VS", 2027, "1-1 3-19 5-6 5-27 8-1 8-15 11-1 12-8 12-25"],
        ["CH-ZG", 2026, "1-1 4-3 5-14 6-4 8-1 8-15 11-1 12-8 12-25"],
        ["CH-ZG", 2027, "1-1 3-26 5-6 5-27 8-1 8-15 11-1 12-8 12-25"],
        ["CH-ZH", 2026, "1-1 4-3 4-6 5-1 5-14 5-25 8-1 12-25 12-26"],
        ["CH-ZH", 2027, "1-1 3-26 3-29 5-1 5-6 5-17 8-1 12-25 12-26"]
    ],
    // gov.uk/bank-holidays
    "United Kingdom": [
        ["GB-EAW", 2026, "1-1 4-3 4-6 5-4 5-25 8-31 12-25 12-26 12-28"],
        ["GB-EAW", 2027, "1-1 3-26 3-29 5-3 5-31 8-30 12-25 12-26 12-27 12-28"],
        ["GB-SCT", 2026, "1-1 1-2 4-3 5-4 5-25 6-15 8-3 11-30 12-25 12-26 12-28"],
        ["GB-SCT", 2027, "1-1 1-2 1-4 3-26 5-3 5-31 8-2 11-30 12-25 12-26 12-27 12-28"],
        ["GB-SCT", 2028, "1-1 1-2 1-3 1-4 4-14 5-1 5-29 8-7 11-30 12-25 12-26"],
        ["GB-NIR", 2026, "1-1 3-17 4-3 4-6 5-4 5-25 7-12 7-13 8-31 12-25 12-26 12-28"],
        ["GB-NIR", 2027, "1-1 3-17 3-26 3-29 5-3 5-31 7-12 8-30 12-25 12-26 12-27 12-28"],
        ["GB", 2027, "1-1 3-26 5-3 5-31 12-25 12-26 12-27 12-28"]
    ],
    // opm.gov "Federal holidays"; New Year's Day 2028 is observed on 31 December 2027
    "United States": [
        ["US", 2026, "1-1 1-19 2-16 5-25 6-19 7-3 7-4 9-7 10-12 11-11 11-26 12-25"],
        ["US", 2027, "1-1 1-18 2-15 5-31 6-18 6-19 7-4 7-5 9-6 10-11 11-11 11-25 12-24 12-25 12-31"],
        ["US", 2028, "1-1 1-17 2-21 5-29 6-19 7-4 9-4 10-9 11-10 11-11 11-23 12-25"]
    ]
};

for (const country in PUBLISHED)
    test(`${country}: the published days`, () => {
        for (const [region, year, expected] of PUBLISHED[country])
            assert.equal(days(year, region), expected, `${region} ${year}`);
    });

test("every country but Germany is in the published lists, for two years", () => {
    const seen = Object.values(PUBLISHED).filter(l => new Set(l.map(x => x[1])).size >= 2).map(l => Hol.countryOf(l[0][0]));
    assert.deepEqual(Object.keys(Hol.data).filter(c => !seen.includes(c)), ["DE"]);
});

test("Germany: Easter and what hangs on it, the states' own days, off", () => {
    assert.deepEqual([2024, 2025, 2026, 2027].map(y => iso(Hol.easter(y))), ["2024-3-31", "2025-4-20", "2026-4-5", "2027-3-28"]);
    assert.equal(Hol.name(new Date(2026, 5, 4), "DE-RP"), "Corpus Christi");
    assert.equal(Hol.name(new Date(2026, 5, 4), "DE-BE"), "");
    assert.equal(Hol.name(new Date(2026, 10, 18), "DE-SN"), "Repentance Day");
    assert.equal(Hol.name(new Date(2023, 10, 22), "DE-SN"), "Repentance Day");
    assert.equal(days(2026, "DE"), "1-1 4-3 4-6 5-1 5-14 5-25 10-3 12-25 12-26");
    assert.equal(Hol.list(2026, "DE-BY").length, 13);
    assert.equal(Hol.list(2026, "off").length, 0);
    assert.equal(iso(Hol.next(new Date(2026, 11, 25), "DE").date), "2026-12-26");
    assert.equal(iso(Hol.next(new Date(2026, 11, 26), "DE").date), "2027-1-1");
    assert.equal(Hol.next(new Date(2026, 11, 26), "off"), null);
});

test("names: a day moved off the weekend says so, two on one day both show, special cases", () => {
    assert.equal(Hol.name(new Date(2027, 11, 31), "US"), "New Year's Day (observed)");
    assert.equal(Hol.name(new Date(2026, 11, 28), "GB-SCT"), "Boxing Day (substitute day)");
    assert.equal(Hol.name(new Date(2022, 11, 27), "GB"), "Christmas Day (substitute day)");
    assert.equal(Hol.name(new Date(2027, 4, 17), "NO"), "Constitution Day · Whit Monday");
    assert.equal(Hol.name(new Date(2025, 3, 26), "NL"), "King's Day");
    assert.equal(Hol.name(new Date(2030, 1, 1), "IE"), "St Brigid's Day");
});

test("\"system\" is the locale's country where there is a list, else none", () => {
    for (const [locale, country] of [["de_DE", "DE"], ["de_AT.UTF-8", "AT"], ["en_US", "US"], ["nl_BE", "BE"], ["en_GB.UTF-8", "GB"], ["uz_Latn_FR", "FR"], ["pt_PT", "off"], ["C", "off"], ["", "off"]])
        assert.equal(Hol.resolve("system", locale), country, locale);
    for (const c of Object.keys(Hol.data))
        assert.equal(Hol.resolve("system", "xx_" + c), c);
    assert.equal(Hol.resolve("DE-RP", "en_US"), "DE-RP", "a chosen region stays");
    assert.equal(Hol.list(2026, "system").length, 0, "no Qt here: no locale, no holidays");
    assert.equal(Hol.about("system", "pt_PT"), "There is no list for the system's country yet");
    assert.match(Hol.about("system", "de_CH"), /Switzerland.*cantons/);
    assert.equal(Hol.about("CH-ZH", ""), Hol.about("DE", ""), "a part's list leaves nothing out");
    assert.match(Hol.about("CH-AG", ""), /districts/);
    assert.match(Hol.about("ES-CT", ""), /2027/);
});

test("an unknown country or region has no holidays and no error", () => {
    for (const r of ["XX", "BW", "DE-XX", "FR-BY", "", undefined, null]) {
        assert.equal(Hol.list(2026, r).length, 0, String(r));
        assert.equal(Hol.next(new Date(2026, 0, 1), r), null);
        assert.equal(Hol.name(new Date(2026, 11, 25), r), "");
        assert.equal(Hol.known(r), false);
    }
});

test("a country's parts: by name in the list, every code of a day is one", () => {
    for (const c of Object.keys(Hol.data)) {
        const parts = Hol.regionsOf(c).slice(1);
        assert.deepEqual([...parts.map(p => p.label)], [...parts.map(p => p.label)].sort((a, b) => a.localeCompare(b, "en")), c);
        const codes = parts.map(p => p.value.split("-")[1]);
        for (const [, name, x] of Hol.data[c].days)
            for (const code of (x?.only ?? x?.without)?.split(" ") ?? [])
                assert.ok(codes.includes(code), `${c}: ${name}: ${code}`);
    }
});

test("the page's rows: countries by name, parts only where there are some", () => {
    const countries = Hol.choices.filter(c => Hol.countryOf(c.value) === c.value).slice(2);
    const names = countries.map(c => c.label);
    assert.deepEqual([...names], [...names].sort());
    assert.deepEqual(countries.map(c => c.value).sort().join(), Object.keys(Hol.data).sort().join());
    assert.equal(Hol.regionsOf("DE-BY").length, 17);
    assert.deepEqual([...Hol.regionsOf("GB").map(r => r.value)], ["GB", "GB-EAW", "GB-NIR", "GB-SCT"]);
    for (const r of ["FR", "off", "system", "XX"])
        assert.equal(Hol.regionsOf(r).length, 0, r);
});
