import Foundation

extension Date {
    var dayLabel: String {
        let isThisYear = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
        let dayAndMonth = Date.FormatStyle.dateTime.day().month(.abbreviated)

        return isThisYear ? formatted(dayAndMonth) : formatted(dayAndMonth.year())
    }
}
