.pragma library

// Recurring dates in the federal holiday calendar, excluding optional observances.
const fixedDates = {
    0: [{ day: 1, name: "Confraternização Universal" }],
    3: [{ day: 21, name: "Tiradentes" }],
    4: [{ day: 1, name: "Dia do Trabalho" }],
    8: [{ day: 7, name: "Independência do Brasil" }],
    9: [{ day: 12, name: "Nossa Senhora Aparecida" }],
    10: [
        { day: 2, name: "Finados" },
        { day: 15, name: "Proclamação da República" },
        { day: 20, name: "Dia da Consciência Negra", since: 2024 }
    ],
    11: [{ day: 25, name: "Natal" }]
};

function goodFriday(year) {
    // Gregorian computus (Meeus/Jones/Butcher), then two days before Easter.
    const cycle = year % 19;
    const century = Math.floor(year / 100);
    const yearInCentury = year % 100;
    const leapCenturies = Math.floor(century / 4);
    const correction = Math.floor((century - Math.floor((century + 8) / 25) + 1) / 3);
    const moon = (19 * cycle + century - leapCenturies - correction + 15) % 30;
    const weekday = (32 + 2 * (century % 4) + 2 * Math.floor(yearInCentury / 4) - moon - yearInCentury % 4) % 7;
    const adjustment = Math.floor((cycle + 11 * moon + 22 * weekday) / 451);
    const easter = moon + weekday - 7 * adjustment + 114;
    return new Date(year, Math.floor(easter / 31) - 1, easter % 31 - 1, 12);
}

function forMonth(year, month) {
    const holidays = (fixedDates[month] || []).filter(holiday => !holiday.since || year >= holiday.since);
    const friday = goodFriday(year);
    if (friday.getMonth() === month)
        holidays.push({ day: friday.getDate(), name: "Paixão de Cristo" });
    return holidays.sort((a, b) => a.day - b.day);
}

function forYear(year) {
    let holidays = [];
    for (let month = 0; month < 12; month++)
        holidays = holidays.concat(forMonth(year, month).map(holiday => ({ month, day: holiday.day, name: holiday.name })));
    return holidays;
}

// The ISO week a date falls in: weeks start on Monday, and the first one holds the year's first Thursday.
function isoWeek(date) {
    const thursday = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
    thursday.setUTCDate(thursday.getUTCDate() + 4 - (thursday.getUTCDay() || 7));
    return Math.ceil(((thursday - Date.UTC(thursday.getUTCFullYear(), 0, 1)) / 86400000 + 1) / 7);
}
