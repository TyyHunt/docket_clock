module Sources
  class PrintedHour
    PATTERN = /\b(1[0-2]|0?[1-9])(?::([0-5]\d))?\s*([ap])\.m\.\s+Eastern(?:\s+(?:Standard|Daylight))?\s+Time/
    TIME_WORDS = /[ap]\.m\.|midnight|noon/i
    SENTENCE_BREAK = /(?<=\.)(?<![ap]\.m\.)\s+(?=[A-Z])/

    Result = Data.define(:closes_at, :precision, :raw, :note)

    def self.call(close_on, dates)
      date = Date.iso8601(close_on)
      sentences = dates.to_s.split(SENTENCE_BREAK).select { |sentence| sentence.squish.include?(date.strftime("%B %-d, %Y")) }
      text = sentences.join(" ")
      raw = [ close_on, *sentences ].join("\n")
      eastern = Time.find_zone("America/New_York")
      times = text.scan(PATTERN)
      hour, minute, meridiem = times.first

      if times.one? && text.scan(TIME_WORDS).one? && !(hour == "12" && meridiem == "a")
        closes_at = eastern.local(date.year, date.month, date.day, hour.to_i % 12 + (meridiem == "p" ? 12 : 0), minute.to_i)
        Result.new(closes_at: closes_at, precision: "instant", raw: raw, note: nil)
      else
        closes_at = eastern.local(date.year, date.month, date.day).change(hour: 23, min: 59, sec: 59)
        Result.new(closes_at: closes_at, precision: "day", raw: raw, note: TIME_WORDS.match?(dates.to_s) ? "time_not_read" : nil)
      end
    end
  end
end
