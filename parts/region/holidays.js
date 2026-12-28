.pragma library

// drift · Region & Location: public holidays by country, computed from the rules below (nothing is
// fetched). `region` is "system" (the country of the system's locale, where there is a list for it),
// "off", a country ("DE": the days the whole country has) or a part of one ("DE-BY", ISO 3166-2).

// Every value the setting has. A country's parts follow it.
var choices = [
    { value: "system", label: "The system's country" },
    { value: "off", label: "Off" },
    { value: "AU", label: "Australia" },
    { value: "AU-ACT", label: "Australian Capital Territory" },
    { value: "AU-NSW", label: "New South Wales" },
    { value: "AU-NT", label: "Northern Territory" },
    { value: "AU-QLD", label: "Queensland" },
    { value: "AU-SA", label: "South Australia" },
    { value: "AU-TAS", label: "Tasmania" },
    { value: "AU-VIC", label: "Victoria" },
    { value: "AU-WA", label: "Western Australia" },
    { value: "AT", label: "Austria" },
    { value: "BE", label: "Belgium" },
    { value: "CA", label: "Canada" },
    { value: "CA-AB", label: "Alberta" },
    { value: "CA-BC", label: "British Columbia" },
    { value: "CA-MB", label: "Manitoba" },
    { value: "CA-NL", label: "Newfoundland and Labrador" },
    { value: "CA-NS", label: "Nova Scotia" },
    { value: "CA-ON", label: "Ontario" },
    { value: "CA-PE", label: "Prince Edward Island" },
    { value: "CA-SK", label: "Saskatchewan" },
    { value: "DK", label: "Denmark" },
    { value: "FI", label: "Finland" },
    { value: "FR", label: "France" },
    { value: "DE", label: "Germany" },
    { value: "DE-BW", label: "Baden-Württemberg" },
    { value: "DE-BY", label: "Bavaria" },
    { value: "DE-BE", label: "Berlin" },
    { value: "DE-BB", label: "Brandenburg" },
    { value: "DE-HB", label: "Bremen" },
    { value: "DE-HH", label: "Hamburg" },
    { value: "DE-HE", label: "Hesse" },
    { value: "DE-NI", label: "Lower Saxony" },
    { value: "DE-MV", label: "Mecklenburg-Vorpommern" },
    { value: "DE-NW", label: "North Rhine-Westphalia" },
    { value: "DE-RP", label: "Rhineland-Palatinate" },
    { value: "DE-SL", label: "Saarland" },
    { value: "DE-SN", label: "Saxony" },
    { value: "DE-ST", label: "Saxony-Anhalt" },
    { value: "DE-SH", label: "Schleswig-Holstein" },
    { value: "DE-TH", label: "Thuringia" },
    { value: "IE", label: "Ireland" },
    { value: "IT", label: "Italy" },
    { value: "NL", label: "Netherlands" },
    { value: "NO", label: "Norway" },
    { value: "PL", label: "Poland" },
    { value: "ES", label: "Spain" },
    { value: "ES-AN", label: "Andalusia" },
    { value: "ES-AR", label: "Aragon" },
    { value: "ES-AS", label: "Asturias" },
    { value: "ES-IB", label: "Balearic Islands" },
    { value: "ES-PV", label: "Basque Country" },
    { value: "ES-CN", label: "Canary Islands" },
    { value: "ES-CB", label: "Cantabria" },
    { value: "ES-CL", label: "Castile and León" },
    { value: "ES-CM", label: "Castilla-La Mancha" },
    { value: "ES-CT", label: "Catalonia" },
    { value: "ES-CE", label: "Ceuta" },
    { value: "ES-MD", label: "Community of Madrid" },
    { value: "ES-EX", label: "Extremadura" },
    { value: "ES-GA", label: "Galicia" },
    { value: "ES-RI", label: "La Rioja" },
    { value: "ES-ML", label: "Melilla" },
    { value: "ES-NC", label: "Navarre" },
    { value: "ES-MC", label: "Region of Murcia" },
    { value: "ES-VC", label: "Valencian Community" },
    { value: "SE", label: "Sweden" },
    { value: "CH", label: "Switzerland" },
    { value: "CH-AG", label: "Aargau" },
    { value: "CH-AR", label: "Appenzell Ausserrhoden" },
    { value: "CH-AI", label: "Appenzell Innerrhoden" },
    { value: "CH-BL", label: "Basel-Landschaft" },
    { value: "CH-BS", label: "Basel-Stadt" },
    { value: "CH-BE", label: "Bern" },
    { value: "CH-FR", label: "Fribourg" },
    { value: "CH-GE", label: "Geneva" },
    { value: "CH-GL", label: "Glarus" },
    { value: "CH-GR", label: "Graubünden" },
    { value: "CH-JU", label: "Jura" },
    { value: "CH-LU", label: "Lucerne" },
    { value: "CH-NE", label: "Neuchâtel" },
    { value: "CH-NW", label: "Nidwalden" },
    { value: "CH-OW", label: "Obwalden" },
    { value: "CH-SH", label: "Schaffhausen" },
    { value: "CH-SZ", label: "Schwyz" },
    { value: "CH-SO", label: "Solothurn" },
    { value: "CH-SG", label: "St. Gallen" },
    { value: "CH-TG", label: "Thurgau" },
    { value: "CH-TI", label: "Ticino" },
    { value: "CH-UR", label: "Uri" },
    { value: "CH-VS", label: "Valais" },
    { value: "CH-VD", label: "Vaud" },
    { value: "CH-ZG", label: "Zug" },
    { value: "CH-ZH", label: "Zurich" },
    { value: "GB", label: "United Kingdom" },
    { value: "GB-EAW", label: "England and Wales" },
    { value: "GB-NIR", label: "Northern Ireland" },
    { value: "GB-SCT", label: "Scotland" },
    { value: "US", label: "United States" }
];

// One country: its days and, where it applies, `more` (what the list leaves out, for the settings
// page), `observed` (what a day with `moves` adds when it falls on a weekend: "nearest" is the
// Friday before a Saturday and the Monday after a Sunday, "next" the next weekday that is no
// holiday) and `observedName`.
//
// One day: [when, name, extra]. `when` is "10-3" (3 October), "easter+1" (days from Easter Sunday),
// "Mon 5-1" (the first Monday on or after 1 May; the last one of May is "Mon 5-25") or a function
// of the year that gives one of these. `extra`: `only` (these parts of the country), `without` (the
// country and all its parts but these), `from` and `until` (first and last year), `years` (only these),
// `not` (all but these), `on` (a function of the year: whether it is one then), `moves`.
// `partMore`: what a part's list leaves out, by its code ("*": any other).
var data = {
    AU: {
        more: "States and territories have more",
        partMore: {
            NT: "Each region has its show day too",
            QLD: "Each district has its show day too",
            TAS: "Each region has a day of its own too",
            VIC: "The Friday before the AFL Grand Final once its date is set",
            WA: "Show Day, new in 2028, once its date is set"
        },
        observed: "next",
        observedName: "observed",
        days: [
            ["1-1", "New Year's Day", { moves: true }],
            ["1-26", "Australia Day", { moves: true }],
            // Western Australia moves three days in 2028; its Labour Day is a week later in the years
            // of a state election.
            ["Mon 3-1", "Labour Day", { only: "WA", until: 2027 }],
            [y => (y - 2025) % 4 === 0 ? "Mon 3-15" : "Mon 3-8", "Labour Day", { only: "WA", from: 2028 }],
            ["Mon 3-8", "Labour Day", { only: "VIC" }],
            ["Mon 3-8", "Eight Hours Day", { only: "TAS" }],
            ["Mon 3-8", "Adelaide Cup Day", { only: "SA" }],
            ["Mon 3-8", "Canberra Day", { only: "ACT" }],
            ["easter-2", "Good Friday"],
            ["easter-1", "Easter Saturday", { only: "ACT NSW NT QLD SA VIC" }],
            ["easter-1", "Easter Saturday", { only: "WA", from: 2028 }],
            ["easter+0", "Easter Sunday", { only: "ACT NSW NT QLD SA VIC WA" }],
            ["easter+0", "Easter Sunday", { only: "TAS", from: 2027 }],
            ["easter+1", "Easter Monday"],
            ["4-25", "Anzac Day"],
            // The Monday after an Anzac Day on a weekend, or only after one on a Sunday.
            ["Mon 4-26", "Anzac Day (observed)", { only: "ACT WA", on: y => weekday(y, 4, 25) % 6 === 0 }],
            ["Mon 4-26", "Anzac Day (observed)", { only: "NT QLD", on: y => weekday(y, 4, 25) === 0 }],
            ["Mon 4-26", "Anzac Day (observed)", { only: "NSW", years: [2026, 2027] }],
            ["Mon 5-1", "Labour Day", { only: "QLD" }],
            ["Mon 5-1", "May Day", { only: "NT" }],
            ["Mon 5-27", "Reconciliation Day", { only: "ACT" }],
            ["Mon 6-1", "Western Australia Day", { only: "WA", until: 2027 }],
            ["Mon 6-8", "King's Birthday", { only: "ACT NSW NT SA TAS VIC" }],
            ["Mon 6-8", "King's Birthday", { only: "WA", from: 2028 }],
            ["Mon 8-1", "Picnic Day", { only: "NT" }],
            ["9-22", "National Day of Mourning", { years: [2022] }],
            ["Mon 9-24", "King's Birthday", { only: "WA", until: 2027 }],
            ["9-25", "Friday before the AFL Grand Final", { only: "VIC", years: [2026] }],
            ["Mon 10-1", "King's Birthday", { only: "QLD" }],
            ["Mon 10-1", "Labour Day", { only: "ACT NSW SA" }],
            ["Tue 11-1", "Melbourne Cup Day", { only: "VIC" }],
            ["Mon 11-8", "Western Australia Day", { only: "WA", from: 2028 }],
            ["12-25", "Christmas Day", { moves: true }],
            ["12-26", "Boxing Day", { moves: true }]
        ]
    },
    AT: {
        days: [
            ["1-1", "New Year's Day"],
            ["1-6", "Epiphany"],
            ["easter+1", "Easter Monday"],
            ["5-1", "Labour Day"],
            ["easter+39", "Ascension Day"],
            ["easter+50", "Whit Monday"],
            ["easter+60", "Corpus Christi"],
            ["8-15", "Assumption Day"],
            ["10-26", "National Day"],
            ["11-1", "All Saints' Day"],
            ["12-8", "Immaculate Conception"],
            ["12-25", "Christmas Day"],
            ["12-26", "St Stephen's Day"]
        ]
    },
    BE: {
        days: [
            ["1-1", "New Year's Day"],
            ["easter+1", "Easter Monday"],
            ["5-1", "Labour Day"],
            ["easter+39", "Ascension Day"],
            ["easter+50", "Whit Monday"],
            ["7-21", "National Day"],
            ["8-15", "Assumption Day"],
            ["11-1", "All Saints' Day"],
            ["11-11", "Armistice Day"],
            ["12-25", "Christmas Day"]
        ]
    },
    CA: {
        more: "Federal holidays; provinces and territories have their own",
        days: [
            ["1-1", "New Year's Day"],
            ["Mon 2-15", "Family Day", { only: "AB BC ON SK" }],
            ["Mon 2-15", "Louis Riel Day", { only: "MB" }],
            ["Mon 2-15", "Heritage Day", { only: "NS" }],
            ["Mon 2-15", "Islander Day", { only: "PE" }],
            ["easter-2", "Good Friday"],
            ["Mon 5-18", "Victoria Day", { without: "NL NS PE" }],
            ["7-1", "Canada Day", { without: "NL" }],
            ["7-1", "Memorial Day", { only: "NL" }],
            ["7-2", "Canada Day (observed)", { only: "AB", on: y => weekday(y, 7, 1) === 0 }],
            ["Mon 8-1", "British Columbia Day", { only: "BC" }],
            ["Mon 8-1", "Saskatchewan Day", { only: "SK" }],
            ["Mon 9-1", "Labour Day"],
            ["9-30", "National Day for Truth and Reconciliation", { from: 2021, without: "AB NL NS ON SK" }],
            ["Mon 10-8", "Thanksgiving Day", { without: "NL NS PE" }],
            ["11-11", "Remembrance Day", { without: "MB ON" }],
            ["12-25", "Christmas Day"],
            ["12-26", "Boxing Day", { without: "AB BC MB NL NS PE SK" }]
        ]
    },
    DK: {
        days: [
            ["1-1", "New Year's Day"],
            ["easter-3", "Maundy Thursday"],
            ["easter-2", "Good Friday"],
            ["easter+0", "Easter Sunday"],
            ["easter+1", "Easter Monday"],
            ["easter+26", "Great Prayer Day", { until: 2023 }],
            ["easter+39", "Ascension Day"],
            ["easter+49", "Whit Sunday"],
            ["easter+50", "Whit Monday"],
            ["12-25", "Christmas Day"],
            ["12-26", "Second Day of Christmas"]
        ]
    },
    FI: {
        days: [
            ["1-1", "New Year's Day"],
            ["1-6", "Epiphany"],
            ["easter-2", "Good Friday"],
            ["easter+0", "Easter Sunday"],
            ["easter+1", "Easter Monday"],
            ["5-1", "May Day"],
            ["easter+39", "Ascension Day"],
            ["easter+49", "Whit Sunday"],
            ["Sat 6-20", "Midsummer Day"],
            ["Sat 10-31", "All Saints' Day"],
            ["12-6", "Independence Day"],
            ["12-25", "Christmas Day"],
            ["12-26", "St Stephen's Day"]
        ]
    },
    FR: {
        more: "Alsace-Moselle and the overseas departments have more",
        days: [
            ["1-1", "New Year's Day"],
            ["easter+1", "Easter Monday"],
            ["5-1", "Labour Day"],
            ["5-8", "Victory Day"],
            ["easter+39", "Ascension Day"],
            ["easter+50", "Whit Monday"],
            ["7-14", "Bastille Day"],
            ["8-15", "Assumption Day"],
            ["11-1", "All Saints' Day"],
            ["11-11", "Armistice Day"],
            ["12-25", "Christmas Day"]
        ]
    },
    DE: {
        days: [
            ["1-1", "New Year's Day"],
            ["1-6", "Epiphany", { only: "BW BY ST" }],
            ["3-8", "International Women's Day", { only: "BE MV" }],
            ["easter-2", "Good Friday"],
            ["easter+0", "Easter Sunday", { only: "BB" }],
            ["easter+1", "Easter Monday"],
            ["5-1", "Labour Day"],
            ["easter+39", "Ascension Day"],
            ["easter+49", "Whit Sunday", { only: "BB" }],
            ["easter+50", "Whit Monday"],
            ["easter+60", "Corpus Christi", { only: "BW BY HE NW RP SL" }],
            ["8-15", "Assumption Day", { only: "BY SL" }],
            ["9-20", "World Children's Day", { only: "TH" }],
            ["10-3", "German Unity Day"],
            ["10-31", "Reformation Day", { only: "BB HB HH MV NI SN ST SH TH" }],
            ["11-1", "All Saints' Day", { only: "BW BY NW RP SL" }],
            // The Wednesday before 23 November.
            ["Wed 11-16", "Repentance Day", { only: "SN" }],
            ["12-25", "Christmas Day"],
            ["12-26", "Boxing Day"]
        ]
    },
    IE: {
        days: [
            ["1-1", "New Year's Day"],
            // The first Monday of February, or the 1st itself when that is a Friday.
            [y => weekday(y, 2, 1) === 5 ? "2-1" : "Mon 2-1", "St Brigid's Day", { from: 2023 }],
            ["3-17", "St Patrick's Day"],
            ["3-18", "Day of Remembrance", { years: [2022] }],
            ["easter+1", "Easter Monday"],
            ["Mon 5-1", "May Day"],
            ["Mon 6-1", "June Holiday"],
            ["Mon 8-1", "August Holiday"],
            ["Mon 10-25", "October Holiday"],
            ["12-25", "Christmas Day"],
            ["12-26", "St Stephen's Day"]
        ]
    },
    IT: {
        more: "Each town's patron saint has a day too",
        days: [
            ["1-1", "New Year's Day"],
            ["1-6", "Epiphany"],
            ["easter+0", "Easter Sunday"],
            ["easter+1", "Easter Monday"],
            ["4-25", "Liberation Day"],
            ["5-1", "Labour Day"],
            ["6-2", "Republic Day"],
            ["8-15", "Assumption Day"],
            ["10-4", "St Francis' Day", { from: 2026 }],
            ["11-1", "All Saints' Day"],
            ["12-8", "Immaculate Conception"],
            ["12-25", "Christmas Day"],
            ["12-26", "St Stephen's Day"]
        ]
    },
    NL: {
        days: [
            ["1-1", "New Year's Day"],
            ["easter-2", "Good Friday"],
            ["easter+0", "Easter Sunday"],
            ["easter+1", "Easter Monday"],
            [y => weekday(y, 4, 27) === 0 ? "4-26" : "4-27", "King's Day"],
            ["5-5", "Liberation Day"],
            ["easter+39", "Ascension Day"],
            ["easter+49", "Whit Sunday"],
            ["easter+50", "Whit Monday"],
            ["12-25", "Christmas Day"],
            ["12-26", "Second Day of Christmas"]
        ]
    },
    NO: {
        days: [
            ["1-1", "New Year's Day"],
            ["easter-3", "Maundy Thursday"],
            ["easter-2", "Good Friday"],
            ["easter+0", "Easter Sunday"],
            ["easter+1", "Easter Monday"],
            ["5-1", "Labour Day"],
            ["5-17", "Constitution Day"],
            ["easter+39", "Ascension Day"],
            ["easter+49", "Whit Sunday"],
            ["easter+50", "Whit Monday"],
            ["12-25", "Christmas Day"],
            ["12-26", "Second Day of Christmas"]
        ]
    },
    PL: {
        days: [
            ["1-1", "New Year's Day"],
            ["1-6", "Epiphany"],
            ["easter+0", "Easter Sunday"],
            ["easter+1", "Easter Monday"],
            ["5-1", "Labour Day"],
            ["5-3", "Constitution Day"],
            ["easter+49", "Whit Sunday"],
            ["easter+60", "Corpus Christi"],
            ["8-15", "Assumption Day"],
            ["11-1", "All Saints' Day"],
            ["11-11", "Independence Day"],
            ["12-24", "Christmas Eve", { from: 2025 }],
            ["12-25", "Christmas Day"],
            ["12-26", "Second Day of Christmas"]
        ]
    },
    ES: {
        more: "Autonomous communities have more and may move one that falls on a Sunday",
        // Every October the communities settle the next year's list (boe.es, "relación de fiestas
        // laborales"): the days they have every year are rules here, what they add or move is under its
        // `years`, 2024 to 2027 so far.
        partMore: { "*": "Days moved for one year are known up to 2027" },
        days: [
            ["1-1", "New Year's Day"],
            ["1-6", "Epiphany"],
            ["easter-47", "Shrove Tuesday", { only: "EX", years: [2024] }],
            ["2-28", "Andalusia Day", { only: "AN" }],
            ["3-1", "Andalusia Day (observed)", { only: "AN", years: [2027] }],
            ["3-1", "Balearic Islands Day", { only: "IB" }],
            ["3-2", "Balearic Islands Day (observed)", { only: "IB", years: [2026] }],
            ["3-19", "St Joseph's Day", { only: "MC VC" }],
            ["3-19", "St Joseph's Day", { only: "GA NC", years: [2026, 2027] }],
            ["3-19", "St Joseph's Day", { only: "PV", years: [2026] }],
            ["3-19", "St Joseph's Day", { only: "MD", years: [2027] }],
            ["3-31", "Eid al-Fitr", { only: "ML", years: [2025] }],
            ["3-20", "Eid al-Fitr", { only: "ML", years: [2026] }],
            ["3-10", "Eid al-Fitr", { only: "ML", years: [2027] }],
            ["easter-3", "Maundy Thursday", { only: "AN AR AS CB CE CL CM CN EX GA IB MC MD ML NC PV RI" }],
            ["easter-2", "Good Friday"],
            ["easter+1", "Easter Monday", { only: "CT NC PV RI VC" }],
            ["easter+1", "Easter Monday", { only: "IB", years: [2024, 2026, 2027] }],
            ["easter+1", "Easter Monday", { only: "CB", years: [2024] }],
            ["easter+1", "Easter Monday", { only: "CM", years: [2026] }],
            ["4-23", "Aragon Day", { only: "AR" }],
            ["4-23", "Castile and León Day", { only: "CL" }],
            ["5-1", "Labour Day"],
            ["5-2", "Community of Madrid Day", { only: "MD" }],
            ["5-17", "Galician Literature Day", { only: "GA" }],
            ["5-30", "Canary Islands Day", { only: "CN" }],
            ["5-31", "Castilla-La Mancha Day", { only: "CM" }],
            ["easter+60", "Corpus Christi", { only: "CM" }],
            ["6-17", "Eid al-Adha", { only: "CE ML", years: [2024] }],
            ["6-6", "Eid al-Adha", { only: "CE ML", years: [2025] }],
            ["5-27", "Eid al-Adha", { only: "CE ML", years: [2026] }],
            ["5-17", "Eid al-Adha", { only: "CE ML", years: [2027] }],
            ["6-9", "La Rioja Day", { only: "RI" }],
            ["6-10", "La Rioja Day (observed)", { only: "RI", years: [2024] }],
            ["6-9", "Region of Murcia Day", { only: "MC" }],
            ["6-24", "St John's Day", { only: "CT" }],
            ["6-24", "St John's Day", { only: "VC", years: [2024, 2025, 2026] }],
            ["6-24", "St John's Day", { only: "GA", years: [2026] }],
            ["7-25", "St James' Day", { only: "PV" }],
            ["7-25", "St James' Day, Galicia Day", { only: "GA" }],
            ["7-25", "St James' Day", { only: "MD NC", years: [2024, 2025] }],
            ["7-25", "St James' Day", { only: "CB", years: [2024] }],
            ["7-28", "Cantabrian Institutions Day", { only: "CB" }],
            ["8-5", "Our Lady of Africa", { only: "CE" }],
            ["8-15", "Assumption Day"],
            ["8-16", "Assumption Day (observed)", { only: "AN AR AS CL CN MD", years: [2027] }],
            ["10-11", "Assumption Day (observed)", { only: "EX", years: [2027] }],
            ["9-2", "Ceuta Day", { only: "CE", years: [2026] }],
            ["9-8", "Asturias Day", { only: "AS" }],
            ["9-9", "Asturias Day (observed)", { only: "AS", years: [2024] }],
            ["9-8", "Extremadura Day", { only: "EX" }],
            ["9-11", "National Day of Catalonia", { only: "CT" }],
            ["9-15", "Our Lady of Bien Aparecida", { only: "CB" }],
            ["10-7", "First Basque Government", { only: "PV", years: [2027] }],
            ["10-9", "Valencian Community Day", { only: "VC" }],
            ["10-12", "National Day"],
            ["10-13", "National Day (observed)", { only: "AN AR AS CL EX", years: [2025] }],
            ["11-1", "All Saints' Day"],
            ["11-2", "All Saints' Day (observed)", { only: "AN AR AS CL CM CN EX MD NC", years: [2026] }],
            ["12-6", "Constitution Day"],
            ["12-7", "Constitution Day (observed)", { only: "AN AR AS CB CL EX MC MD ML RI", years: [2026] }],
            ["12-8", "Immaculate Conception"],
            ["12-9", "Immaculate Conception (observed)", { only: "AN AR AS CL EX MC ML", years: [2024] }],
            ["12-25", "Christmas Day"],
            ["12-26", "St Stephen's Day", { only: "CT" }],
            ["12-26", "St Stephen's Day", { only: "IB", years: [2025, 2026] }]
        ]
    },
    SE: {
        days: [
            ["1-1", "New Year's Day"],
            ["1-6", "Epiphany"],
            ["easter-2", "Good Friday"],
            ["easter+0", "Easter Sunday"],
            ["easter+1", "Easter Monday"],
            ["5-1", "May Day"],
            ["easter+39", "Ascension Day"],
            ["easter+49", "Whit Sunday"],
            ["6-6", "National Day"],
            ["Sat 6-20", "Midsummer Day"],
            ["Sat 10-31", "All Saints' Day"],
            ["12-25", "Christmas Day"],
            ["12-26", "Second Day of Christmas"]
        ]
    },
    CH: {
        more: "Only the days all cantons have; each canton has more",
        partMore: {
            AG: "Only the days all its districts have",
            FR: "Only the days all its communes have",
            SO: "Only the days all its districts have"
        },
        days: [
            ["1-1", "New Year's Day"],
            ["1-2", "Berchtold's Day", { only: "BE TG VD" }],
            // Neuchâtel has the second day of the New Year and of Christmas only on a Monday.
            ["1-2", "Berchtold's Day", { only: "NE", on: y => weekday(y, 1, 2) === 1 }],
            ["1-6", "Epiphany", { only: "TI" }],
            ["3-1", "Republic Day", { only: "NE" }],
            ["3-19", "St Joseph's Day", { only: "SZ VS" }],
            // The first Thursday of April, a week later when that is in Holy Week.
            [y => dateOf("Thu 4-1", y).getTime() === dateOf("easter-3", y).getTime() ? "Thu 4-8" : "Thu 4-1", "Näfels Pilgrimage", { only: "GL" }],
            ["easter-2", "Good Friday", { only: "AG AI AR BE BL BS FR GE GL GR JU LU NE NW OW SG SH SO SZ TG UR VD ZG ZH" }],
            ["easter+1", "Easter Monday", { only: "AI AR BE BL BS GE GL GR JU SG SH TG TI VD ZH" }],
            ["5-1", "Labour Day", { only: "BL BS JU NE SH ZH" }],
            ["5-1", "Labour Day (afternoon)", { only: "SO" }],
            ["easter+39", "Ascension Day"],
            ["easter+50", "Whit Monday", { only: "AI AR BE BL BS GE GR JU SG SH TG VD ZH" }],
            ["easter+60", "Corpus Christi", { only: "AI JU LU NW OW SZ UR VS ZG" }],
            ["8-1", "National Day"],
            ["8-15", "Assumption Day", { only: "LU NW OW SZ TI UR VS ZG" }],
            // The Thursday after the first Sunday of September, the Monday after the third.
            ["Thu 9-5", "Geneva Fast", { only: "GE" }],
            ["Mon 9-16", "Federal Fast Monday", { only: "VD" }],
            ["11-1", "All Saints' Day", { only: "GL LU NW OW SG SZ TI UR VS ZG" }],
            ["12-8", "Immaculate Conception", { only: "NW OW UR VS ZG" }],
            ["12-25", "Christmas Day"],
            ["12-26", "St Stephen's Day", { only: "BE BL BS GL GR LU SG SH TG TI ZH" }],
            // Not where it would make three days off in a row.
            ["12-26", "St Stephen's Day", { only: "AI AR", on: y => [1, 5].indexOf(weekday(y, 12, 25)) < 0 }],
            ["12-26", "St Stephen's Day", { only: "NE", on: y => weekday(y, 12, 26) === 1 }],
            ["12-31", "Restoration of the Republic", { only: "GE" }]
        ]
    },
    GB: {
        observed: "next",
        observedName: "substitute day",
        days: [
            ["1-1", "New Year's Day", { moves: true }],
            ["1-2", "2nd January", { only: "SCT", moves: true }],
            ["3-17", "St Patrick's Day", { only: "NIR", moves: true }],
            ["easter-2", "Good Friday"],
            ["easter+1", "Easter Monday", { only: "EAW NIR" }],
            ["Mon 5-1", "Early May bank holiday", { not: [2020] }],
            ["5-8", "Early May bank holiday (VE Day)", { years: [2020] }],
            ["5-8", "Coronation of King Charles III", { years: [2023] }],
            ["Mon 5-25", "Spring bank holiday", { not: [2022] }],
            ["6-2", "Spring bank holiday", { years: [2022] }],
            ["6-3", "Platinum Jubilee", { years: [2022] }],
            ["6-15", "World Cup bank holiday", { only: "SCT", years: [2026] }],
            ["7-12", "Battle of the Boyne", { only: "NIR", moves: true }],
            ["Mon 8-1", "Summer bank holiday", { only: "SCT" }],
            ["Mon 8-25", "Summer bank holiday", { only: "EAW NIR" }],
            ["9-19", "State Funeral of Queen Elizabeth II", { years: [2022] }],
            ["11-30", "St Andrew's Day", { only: "SCT", moves: true }],
            ["12-25", "Christmas Day", { moves: true }],
            ["12-26", "Boxing Day", { moves: true }]
        ]
    },
    US: {
        more: "Federal holidays; states have more",
        observed: "nearest",
        observedName: "observed",
        days: [
            ["1-1", "New Year's Day", { moves: true }],
            ["Mon 1-15", "Martin Luther King Jr. Day"],
            ["Mon 2-15", "Washington's Birthday"],
            ["Mon 5-25", "Memorial Day"],
            ["6-19", "Juneteenth", { from: 2021, moves: true }],
            ["7-4", "Independence Day", { moves: true }],
            ["Mon 9-1", "Labor Day"],
            ["Mon 10-8", "Columbus Day"],
            ["11-11", "Veterans Day", { moves: true }],
            ["Thu 11-22", "Thanksgiving Day"],
            ["12-25", "Christmas Day", { moves: true }]
        ]
    }
};

// The settings page's second row: the parts of `region`'s country, [] where it has none here.
function regionsOf(region) {
    const c = countryOf(region), parts = choices.filter(x => x.value.startsWith(c + "-"));
    return parts.length > 0 ? [{ value: c, label: "Nationwide only" }].concat(parts) : [];
}

// "DE" of "DE-BY"; "system" and "off" stay.
function countryOf(region) {
    return String(region).split("-")[0];
}

function known(region) {
    return choices.some(c => c.value === region);
}

// "system" as the region it stands for in locale `localeName` ("de_DE", "en_US.UTF-8"): the
// locale's country where it has a list, else "off". Any other region as it is.
function resolve(region, localeName) {
    if (region !== "system")
        return region;
    const m = /^[a-z]{2,3}[_-](?:[A-Z][a-z]{3}[_-])?([A-Z]{2})/.exec(String(localeName || ""));
    return m && data[m[1]] ? m[1] : "off";
}

// The system's locale name in Quickshell, "" outside it (the unit tests pass one to resolve).
function systemLocale() {
    return typeof Qt !== "undefined" && Qt.locale ? Qt.locale().name : "";
}

// What the settings page says under the choice.
function about(region, localeName) {
    const real = resolve(region, localeName), c = data[countryOf(real)], part = String(real).split("-")[1];
    if (region === "system" && !c)
        return "There is no list for the system's country yet";
    const more = part ? c?.partMore?.[part] ?? c?.partMore?.["*"] : c?.more;
    return ["Marked in the calendar with a bar under the day"].concat(region === "system" ? choices.find(x => x.value === real).label : [], more ?? []).join(". ");
}

// Easter Sunday (Gregorian computus).
function easter(y) {
    const a = y % 19, b = Math.floor(y / 100), c = y % 100;
    const h = (19 * a + b - Math.floor(b / 4) - Math.floor((b - Math.floor((b + 8) / 25) + 1) / 3) + 15) % 30;
    const l = (32 + 2 * (b % 4) + 2 * Math.floor(c / 4) - h - c % 4) % 7;
    const n = h + l - 7 * Math.floor((a + 11 * h + 22 * l) / 451) + 114;
    return new Date(y, Math.floor(n / 31) - 1, n % 31 + 1, 12);
}

// 0 is Sunday.
function weekday(y, m, d) {
    return new Date(y, m - 1, d, 12).getDay();
}

function plus(date, days) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate() + days, 12);
}

// The date a day's `when` means in `year`.
function dateOf(when, year) {
    if (typeof when === "function")
        when = when(year);
    if (when.startsWith("easter"))
        return plus(easter(year), Number(when.slice(6)));
    const m = /^(?:(\w{3}) )?(\d+)-(\d+)$/.exec(when);
    const day = new Date(year, m[2] - 1, m[3], 12);
    return m[1] ? plus(day, (["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].indexOf(m[1]) - day.getDay() + 7) % 7) : day;
}

// The holidays that `year`'s rules give, an observed day beside the day itself: a New Year's Day on
// a Saturday gives the Friday before too, in the old year.
function ofYear(year, region) {
    const country = data[countryOf(region)], part = region.split("-")[1];
    const out = country.days.filter(([, , x]) => !x || ((!x.only || x.only.split(" ").indexOf(part) >= 0) && (!x.without || x.without.split(" ").indexOf(part) < 0) && (!x.from || year >= x.from) && (!x.until || year <= x.until) && (!x.years || x.years.indexOf(year) >= 0) && (!x.not || x.not.indexOf(year) < 0) && (!x.on || x.on(year))))
        .map(([when, name, x]) => ({ date: dateOf(when, year), name: name, moves: !!x && !!x.moves }));
    const taken = d => out.some(h => h.date.getTime() === d.getTime());
    for (const h of out.filter(h => h.moves && h.date.getDay() % 6 === 0)) {
        let d = plus(h.date, country.observed === "nearest" && h.date.getDay() === 6 ? -1 : 1);
        while (country.observed === "next" && (d.getDay() % 6 === 0 || taken(d)))
            d = plus(d, 1);
        out.push({ date: d, name: h.name + " (" + country.observedName + ")" });
    }
    return out;
}

// [{ date, name }] of the year, in date order.
function list(year, region) {
    region = resolve(region, systemLocale());
    if (region === "off" || !known(region))
        return [];
    return ofYear(year, region).concat(ofYear(year + 1, region)).filter(h => h.date.getFullYear() === year)
        .sort((a, b) => a.date - b.date).map(h => ({ date: h.date, name: h.name }));
}

// The holiday's name on that day, "" on any other.
function name(d, region) {
    return list(d.getFullYear(), region).filter(h => h.date.getMonth() === d.getMonth() && h.date.getDate() === d.getDate()).map(h => h.name).join(" · ");
}

// The first holiday after day `d`: { date, name }, null when off.
function next(d, region) {
    const after = new Date(d.getFullYear(), d.getMonth(), d.getDate(), 23);
    return list(d.getFullYear(), region).concat(list(d.getFullYear() + 1, region)).find(h => h.date > after) ?? null;
}
