import Foundation

extension Date {
    /// The day and month, and the year when it is not this one. The timeline
    /// and search name a day the same way.
    var dayLabel: String {
        Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
            ? formatted(.dateTime.day().month(.abbreviated))
            : formatted(.dateTime.day().month(.abbreviated).year())
    }
}
