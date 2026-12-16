import Foundation

extension SkyFrame.Body {
    var localizedName: String { String(localized: String.LocalizationValue(name), bundle: .module) }

    /// "13° Sagittarius, retrograde"
    var zodiacPlace: String {
        let sign = String(localized: String.LocalizationValue(signName), bundle: .module)
        let place = "\(Int(eclLon.truncatingRemainder(dividingBy: 30)))° \(sign)"
        return isRetrograde ? String(localized: "\(place), retrograde", bundle: .module) : place
    }

    /// "10° up in the southwest", or below the horizon.
    var whereAbouts: String {
        let points = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
        let side = String(localized: String.LocalizationValue(points[Int((azimuthDeg / 45).rounded()) % 8]), bundle: .module)
        let degrees = Int(abs(altitudeDeg).rounded())
        return altitudeDeg >= 0
            ? String(localized: "\(degrees)° up in the \(side)", bundle: .module)
            : String(localized: "\(degrees)° below the horizon in the \(side)", bundle: .module)
    }
}

/// The figures the core draws. Latin names, which are the same in every language the app speaks.
func constellationName(_ code: String) -> String {
    ["Aql": "Aquila", "Aqr": "Aquarius", "Ari": "Aries", "CMa": "Canis Major", "Cap": "Capricornus",
     "Cas": "Cassiopeia", "Cet": "Cetus", "Cnc": "Cancer", "Cru": "Crux", "Cyg": "Cygnus", "Gem": "Gemini",
     "Leo": "Leo", "Lib": "Libra", "Lyr": "Lyra", "Oph": "Ophiuchus", "Ori": "Orion", "Peg": "Pegasus",
     "Psc": "Pisces", "Sco": "Scorpius", "Ser": "Serpens", "Sgr": "Sagittarius", "Tau": "Taurus",
     "UMa": "Ursa Major", "UMi": "Ursa Minor", "Vir": "Virgo"][code] ?? code
}
