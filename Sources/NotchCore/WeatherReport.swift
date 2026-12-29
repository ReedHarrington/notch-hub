import Foundation

/// The weather now and today, as told by Open-Meteo.
public struct WeatherReport: Equatable {
    public var temperature: Double, high: Double, low: Double
    /// Chance of rain or snow today, in percent.
    public var rain: Int?
    public var sunrise: Date, sunset: Date
    public var code: Int
    public var isDay: Bool

    public init(temperature: Double, high: Double, low: Double, rain: Int?, sunrise: Date, sunset: Date, code: Int, isDay: Bool) {
        self.temperature = temperature; self.high = high; self.low = low; self.rain = rain
        self.sunrise = sunrise; self.sunset = sunset; self.code = code; self.isDay = isDay
    }

    public init?(json: Data) {
        struct Reply: Decodable {
            struct Current: Decodable { let temperature_2m: Double, weather_code: Int, is_day: Int }
            struct Daily: Decodable { let temperature_2m_max: [Double], temperature_2m_min: [Double], sunrise: [Double], sunset: [Double], precipitation_probability_max: [Int?] }
            let current: Current, daily: Daily
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: json), let high = reply.daily.temperature_2m_max.first, let low = reply.daily.temperature_2m_min.first,
              let sunrise = reply.daily.sunrise.first, let sunset = reply.daily.sunset.first else { return nil }
        self.init(temperature: reply.current.temperature_2m, high: high, low: low, rain: reply.daily.precipitation_probability_max.first ?? nil,
                  sunrise: Date(timeIntervalSince1970: sunrise), sunset: Date(timeIntervalSince1970: sunset), code: reply.current.weather_code, isDay: reply.current.is_day == 1)
    }

    /// The position is rounded to about 10 km, which is all a forecast needs.
    public static func address(latitude: Double, longitude: Double, inFahrenheit: Bool) -> URL {
        func rounded(_ value: Double) -> String { String(format: "%.1f", value) }
        return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(rounded(latitude))&longitude=\(rounded(longitude))"
            + "&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"
            + "&timeformat=unixtime&timezone=auto&forecast_days=1&temperature_unit=\(inFahrenheit ? "fahrenheit" : "celsius")")!
    }

    /// Words and symbol for the WMO weather code.
    public var look: (text: String, symbol: String) {
        switch code {
        case 0: isDay ? ("Sunny", "sun.max.fill") : ("Clear", "moon.stars.fill")
        case 1, 2: ("Partly cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: ("Cloudy", "cloud.fill")
        case 45, 48: ("Fog", "cloud.fog.fill")
        case 51...57: ("Drizzle", "cloud.drizzle.fill")
        case 61...67, 80...82: ("Rain", "cloud.rain.fill")
        case 71...77, 85, 86: ("Snow", "cloud.snow.fill")
        case 95...99: ("Thunderstorm", "cloud.bolt.rain.fill")
        default: ("Weather", "cloud.fill")
        }
    }
}
