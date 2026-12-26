import QtQuick
import QtTest
import "../plugins/clock/BrazilHolidays.js" as BrazilHolidays

TestCase {
    name: "BrazilHolidays"
    function dates(year) { return BrazilHolidays.forYear(year).map(entry => entry.day + "/" + (entry.month + 1)).join(" "); }

    function test_year() {
        compare(dates(2026), "1/1 3/4 21/4 1/5 7/9 12/10 2/11 15/11 20/11 25/12");
        compare(dates(2024), "1/1 29/3 21/4 1/5 7/9 12/10 2/11 15/11 20/11 25/12");
        // Before 20 November became a national holiday.
        verify(!dates(2023).includes("20/11"));
    }
    function test_same_as_months() {
        compare(BrazilHolidays.forYear(2027).filter(entry => entry.month === 10).length, BrazilHolidays.forMonth(2027, 10).length);
        compare(BrazilHolidays.forYear(2026).length, 10);
    }

    function test_isoWeek() {
        const week = (y, m, d) => BrazilHolidays.isoWeek(new Date(y, m - 1, d));
        compare([week(2026, 1, 1), week(2026, 12, 26), week(2027, 1, 1), week(2024, 12, 30), week(2021, 1, 3), week(2021, 1, 4)], [1, 52, 53, 1, 53, 1]);
    }
}
