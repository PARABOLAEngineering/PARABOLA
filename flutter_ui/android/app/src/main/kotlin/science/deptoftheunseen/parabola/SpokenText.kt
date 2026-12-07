package science.deptoftheunseen.parabola

import android.content.res.Resources

/**
 * Turns astrology shorthand ("☽ 12° TAU 34′ Rx", "10:15–11:45") into plain words
 * ("Moon in Taurus, 12 degrees 34 minutes retrograde", "10:15 to 11:45") so that
 * TalkBack and other screen readers never have to voice a bare symbol.
 * All words come from res/values/strings.xml.
 */
object SpokenText {
    // The core's widget formatter: "12° TAU 34′" with an optional " Rx".
    private val POSITION = Regex("""(\d{1,2})°\s*([A-Za-z]{3})\s*(\d{1,2})′""")
    private val SIGN_ABBR = listOf("ARI", "TAU", "GEM", "CAN", "LEO", "VIR", "LIB", "SCO", "SAG", "CAP", "AQU", "PIS")
    private val TIME_RANGE = Regex("""(\d{1,2}:\d{2}(?:\s?[AaPp]\.?[Mm]\.?)?)\s*[–—-]\s*(\d{1,2}:\d{2}(?:\s?[AaPp]\.?[Mm]\.?)?)""")
    private val PADA = Regex("""\bP([1-4])\b""")

    /** "Moon" + "12° TAU 34′" -> "Moon in Taurus, 12 degrees 34 minutes"; otherwise "Label: value". */
    fun labelled(res: Resources, label: String, value: String): String {
        val l = speak(res, label)
        val v = speak(res, value)
        return when {
            l.isEmpty() -> v
            v.isEmpty() -> l
            POSITION.find(value.trim())?.range?.first == 0 -> "$l $v"
            else -> "$l: $v"
        }
    }

    fun speak(res: Resources, text: String): String {
        if (text.isBlank()) return ""
        val signs = res.getStringArray(R.array.spoken_sign_names)
        var s = text.replace("️", "")
        s = POSITION.replace(s) { m ->
            val i = SIGN_ABBR.indexOf(m.groupValues[2].uppercase())
            if (i < 0) m.value
            else res.getString(R.string.spoken_position, signs[i], m.groupValues[1].toInt(), m.groupValues[3].toInt())
        }
        s = TIME_RANGE.replace(s) { m -> res.getString(R.string.spoken_range, m.groupValues[1], m.groupValues[2]) }
        s = PADA.replace(s) { m -> res.getString(R.string.spoken_pada, m.groupValues[1]) }
        for (entry in res.getStringArray(R.array.spoken_words)) {
            val (abbr, word) = entry.split('=', limit = 2)
            s = s.replace(Regex("""\b${Regex.escape(abbr)}\b"""), word)
        }
        val glyphs = res.getStringArray(R.array.spoken_glyphs).map { it.split('=', limit = 2).let { p -> p[0] to p[1] } } +
            signs.mapIndexed { i, name -> String(Character.toChars(0x2648 + i)) to name }
        for ((glyph, word) in glyphs) {
            if (glyph !in s) continue
            // "☉ Sun" must become "Sun", not "Sun Sun".
            if (word.firstOrNull()?.isLetter() == true) {
                s = s.replace(Regex(Regex.escape(glyph) + """\s*(?=${Regex.escape(word)}\b)""", RegexOption.IGNORE_CASE), "")
            }
            s = s.replace(glyph, " $word ")
        }
        return s.replace(Regex("""\s+"""), " ")
            .replace(Regex("""\s+([,.;:])"""), "$1")
            .replace(Regex(""",(\s*,)+"""), ",")
            .trim().trim(',').trim()
    }
}
