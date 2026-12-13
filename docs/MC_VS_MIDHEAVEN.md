# MC (degree) vs Midheaven (place): Hellenistic doctrine and how PARABOLA should show it

Status: research + proposal. KB article `kb://traditions/mc-vs-midheaven` ships with this doc;
the chart-display changes in section 4 are proposed and not built yet.

Provenance note: DeepSeek was asked to do this research but every job was rate-limited (HTTP 429)
before it started, so this was written from Claude's background knowledge of the sources. Nothing
here was re-checked against a source text in this pass. Items marked **(verify)** are the ones
most worth checking against Valens (Riley / Schmidt translations), Porphyry (Holden) and Brennan
before anything is labelled as doctrine in the UI.

## 1. Terminology

| Term | What it names |
|---|---|
| *hōroskopos* | The rising degree **and**, by extension, the whole rising sign: the first place. |
| *mesouranēma* ("mid-heaven", the culmination) | Used both for the **degree** of the ecliptic on the upper meridian and for the **10th sign** from the hōroskopos. Context decides which is meant. |
| *topos* ("place") | A whole sign counted from the hōroskopos. The 10th *topos* is the Midheaven *place*. |
| "degree of the Midheaven" / *moira mesouranēmatos* | The meridian degree: what modern software calls the MC. |

Modern scholars use different labels for the same split. Schmidt and Brennan write "Midheaven" for
the 10th whole-sign place and "the degree of the Midheaven" or "MC" for the meridian degree. Some
translators keep the single word "Midheaven" for both, which is where most modern confusion comes
from.

## 2. Doctrine

**The two can disagree.** The meridian degree is fixed by local sidereal time, while whole-sign places
are counted from the rising sign. With oblique ascension (unequal rising times of signs) the
MC degree can land in the 9th, 10th or 11th whole-sign place. At high latitudes it can even reach
the 8th or 12th. Near the equator, and for signs of roughly equal ascension, it usually lands in
the 10th.

**What the sources do with it:**
- **Topics stay with the place.** Career, action, reputation, and the "practical" significations of
  the Midheaven are read from the 10th *sign* in the whole-sign scheme (Valens, Anthology book II;
  Dorotheus; Firmicus, Mathesis II **(verify chapter numbers)**).
- **The degree adds emphasis to the sign it falls in.** Valens treats the sign holding the MC degree
  as a place of action and prominence even when it isn't the 10th sign. An MC degree in the 11th
  place is the classic case: the 11th then also speaks for action and advancement **(verify: Valens
  Anth. III.2, the "dynamic"/quadrant calculation)**.
- **Quadrant division as a second layer.** Valens (book III) and Porphyry (Introduction ch. 43, the
  method later called "Porphyry houses") divide the quadrants between the angles by degree. That
  layer judges how *busy/operative* (*chrēmatistikos*) a planet is, not which topic it signifies.
  Planets past the MC degree are "declining" in activity even while still in the 10th sign.
  Brennan (2017, ch. 11) argues that this is the original use of quadrant division: whole-sign
  houses for topics, quadrant/degree houses for strength.
- **Ptolemy is degree-based.** Tetrabiblos III.11 (length of life) uses degree zones around the
  angles for the places of the *aphetēs* (releaser), including a zone around the meridian degree
  **(verify zone limits)**. Later traditions that follow Ptolemy therefore lean toward the degree.

**Timing:**
- **Annual profections** count whole signs from the Ascendant. The year that reaches the 10th sign is
  the Midheaven-*place* year. Valens also profects from other points, the MC degree among them, for
  matters of action **(verify)**.
- **Zodiacal Releasing** peak periods are the signs angular to the Lot of Fortune (1st/4th/7th/10th
  from Fortune's *sign*), the 10th from Fortune being the strongest. These are sign-based and
  independent of the MC degree.
- **Predominator / Master of the Nativity:** Porphyry ch. 30 and Antiochus weigh luminaries by the
  *places* they occupy (whole sign, with the operative/averse split). Degree-based placement around
  the meridian enters through the Ptolemaic and medieval hyleg line.

## 3. Medieval and later contrast (brief)

From the Persian/Arabic period on, quadrant systems (Alchabitius, later Regiomontanus and Placidus)
made the MC degree the **cusp of the 10th house**, so place and degree were forced to coincide.
Whole-sign topics faded, and "the 10th house" came to mean "the space after the MC degree". Modern
quadrant practice inherits this, which is why most software labels the MC degree "10th house cusp".

## 4. Proposal for PARABOLA

**(a) Display, Hellenistic Tradition Lens on**
- **Wheel:** keep the MC axis labelled `MC` (the degree). Label the 10th whole sign "Midheaven" (the
  place) in house tooltips and the analysis panel, not on the axis.
- **Analysis panel:** add one line under the angles, e.g. `MC 14° Aquarius: in the 11th place
  (Midheaven place: Capricorn)`. Show it only when the MC is *not* in the 10th sign, plus a neutral
  `MC in the 10th place` otherwise.
- **The badge links to** `kb://traditions/mc-vs-midheaven`.

**(b) Computation:** one integer, no new ephemeris work:
`mc_place = ((sign(MC) − sign(ASC)) mod 12) + 1`. The core already has the ASC and MC on every chart
result (full, sparse and timeline frames now all carry the angles). Flag 9, 10 and 11, and treat
anything else as a high-latitude note. This can live in Dart next to the existing angle display, or as
a `mcPlace` field on the Rust results if the CLI and daemon should report it too (recommended, so
`parabola` CLI output matches the app).

**(c) Which techniques use place vs degree**
| Technique | Use | Basis |
|---|---|---|
| House topics (whole-sign mode) | 10th **sign** | Valens, Dorotheus, Firmicus |
| Annual profections | whole signs from ASC (unchanged) | Valens book IV |
| ZR peak periods | signs angular to Fortune (unchanged) | Valens book IV |
| Planet "busy/declining" strength | MC **degree** via quadrant division | Valens III, Porphyry ch. 43 |
| Predominator (Hellenistic lens) | places (unchanged); keep degree zones for the Ptolemaic option | Porphyry ch. 30; Tetrabiblos III.11 |
| Kurios (Porphyry) | already uses the true astronomical Midheaven in PARABOLA: keep | Porphyry |

So nothing that exists today needs to change its math. The gap is labelling and the one-line
`mc_place` report.

## 5. KB article

Shipped as `kb://traditions/mc-vs-midheaven` in `src/knowledge.rs`, with Hellenistic and Medieval
lens factoids.
