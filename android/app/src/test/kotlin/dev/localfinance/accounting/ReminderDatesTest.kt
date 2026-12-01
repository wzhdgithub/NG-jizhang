package dev.localfinance.accounting

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.TimeZone

class ReminderDatesTest {
    private fun moment(year: Int, month: Int, day: Int, hour: Int, minute: Int) =
        GregorianCalendar(TimeZone.getTimeZone("Asia/Shanghai")).apply {
            clear()
            set(year, month, day, hour, minute)
        }

    @Test
    fun dailyReminderRollsIntoNextYear() {
        val anchor = moment(2026, Calendar.DECEMBER, 31, 22, 45)
        val next = nextDailyReminder(anchor, 20 * 60 + 15)
        assertEquals(moment(2027, Calendar.JANUARY, 1, 20, 15).timeInMillis, next.timeInMillis)
        assertEquals(31, anchor.get(Calendar.DAY_OF_MONTH))
    }

    @Test
    fun creditDateClampsEachMonthFromOriginalDueDay() {
        val anchor = moment(2028, Calendar.JANUARY, 31, 12, 0)
        assertEquals(
            moment(2028, Calendar.FEBRUARY, 29, 9, 0).timeInMillis,
            reminderMoment(anchor, 9 * 60, 1, 31).timeInMillis,
        )
        assertEquals(
            moment(2028, Calendar.MARCH, 31, 9, 0).timeInMillis,
            reminderMoment(anchor, 9 * 60, 2, 31).timeInMillis,
        )
    }
}
