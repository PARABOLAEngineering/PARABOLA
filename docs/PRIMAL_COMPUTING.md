# Primal Computing: the mood of PARABOLA

**Status: canonical.** Every interface decision in PARABOLA answers to this page, from whether a button casts a shadow to where a function lives. Where another design document disagrees, this one wins. It is also the checklist for auditing the interface.

## The idea

Primal Computing is the software philosophy behind PARABOLA. Part of it is this: **an interface is all about the mood you want to set.** Choose the mood first. Layout, colour, depth, motion, words and the place of every function follow from it.

PARABOLA sets two moods at once.

**Intense focus.** You see the fine details and the big picture, and move easily between all the information and functions you want. Even an inebriated person can investigate with whatever techniques they like and remember their original goal the whole time.

**Wonder.** Wonder at the scope of the universe and its influence. Wonder at the beauty of the night sky, and at how the stars can be seen in the people we love.

Both moods are worn lightly. **PARABOLA is fun and mainstream,** even though it holds enough to initiate someone into deep mysteries. It should be such a default that people who don't believe in astrology use it anyway, just to join in when their friends compare charts. The depth waits behind the first screen for whoever wants it. It never makes anyone feel they have walked into a temple they don't belong in, and it never talks down to the person who has studied for years.

## Information flows to you

Relevant information comes to the person; they never have to go looking for the next question. The ease to copy is Instagram, TikTok and Spotify: the next thing is obvious, in the same place, one tap, and ignoring it costs nothing. The purpose is the opposite of theirs. Those apps spend that ease to keep someone scrolling. PARABOLA spends it to take them one step further into the craft, on the chart they already have open.

In PARABOLA, whatever is in view changes one small, familiar spot into the most relevant next step. That might be a planet you tapped, a moment you scrubbed to, an aspect, a person or a search result. Look at Saturn on your Ascendant and the search field offers "When did Saturn last cross your Ascendant?". Scrub the timeline to a lunation and it offers "Who else has the Moon here?". Open a friend's chart and it offers the synastry.

- **Subtle.** It changes in place: a placeholder, a hint under the title, an accent on the control that already does the job. It doesn't pop up, slide in or ask. No badge, sheet or sound.
- **One at a time, always in the same spot.** The suggestion is the single best next question, with its answer one tap away. More is a search away.
- **True to what's on screen.** It is derived on the device from the chart, moment and selection in view, never from ads, trends or other people. Wrong is worse than empty, so with nothing good to offer it shows nothing.
- **Deeper, not elsewhere.** Following it keeps the chart, date and place (F8), and the way back is one step (F2).
- **Everyone gets it.** A screen reader reaches it in the same place with a plain label. Text changes crossfade or simply swap, and no motion competes with the chart.

**Learning remembers where it started.** A beginner who taps a lot sees what it represents, in one line. From there, "How Zodiacal Releasing works" opens the explainer, and the explainer then offers "Release from the Lot of Eros". It remembers which lot the flow started from and goes straight to that lot's timeline on their own chart. The same goes for every learning path: an explanation ends in the person's own chart, at the place they came from, never in a generic example. PARABOLA stays approachable for beginners, and the way in keeps adapting to what each person is exploring.

**The matrix behind it.** The knowledge base is indexed as a glossary-style matrix of topics (love and relationships, career, timing, and so on), linking bodies, houses, signs, aspects, lots and techniques. Usually the suggestion is a direct neighbour of what is in view, like Venus → Taurus. When someone keeps returning to the same thing, it sometimes reaches into the main topic instead: Venus → the 7th house, the Lot of Eros, or Love & relationships. It works on the device from what the person looks at and follows, like a small, private version of a feed algorithm. `crates/parabola-store/src/kb_index.rs` holds the engine and `assets/knowledge/kb_matrix.json` holds the matrix.

This serves both moods. Focus, because the next step is always at hand and the goal stays in view. Wonder, because the chart keeps opening onto something more.

## As easy as a feed, pointed at the craft

Judge a flow by whether a person who has used Spotify, TikTok or Instagram can do it without being taught. Not by copying their screens. By matching their lack of friction.

- **One next thing.** A screen has one obvious continuation, the way a song has a next track and a post has a next post. Everything else is a search or one level deeper (F5, F10).
- **Same place, every time.** The continuation lives where the last one did. People learn a spot, not a menu.
- **One tap, and the chart stays.** Following it does the thing. It does not open a form, ask them to pick the chart again, or dump them in settings (F2, F8).
- **Ignoring it is free.** No badge, streak, nag, or infinite column of more. Empty is better than a wrong nudge (F7, F9).
- **The direction is the craft.** The next tap teaches a technique, answers the question in view, or returns them to their own chart at the place they left. It never exists to hold them in the app. A feed that does not end in the chart has failed, even if it feels smooth.
- **The person can stop.** The way out is as obvious as the way in. PARABOLA does not hide the close, autoplay the next reading, or punish leaving.

If a flow would be obvious in one of those apps and the only change is that it deepens the craft instead of the session, it is the right shape. If it needs a tour, a label for every button, or a reason to keep tapping, it is not.

## How to decide

Ask of every element, in this order:

1. **Which mood does it serve?** If neither, remove it.
2. **Does it hurt the other one?** Beauty that distracts breaks focus. Efficiency that turns a person into a record breaks wonder.
3. **If they truly conflict,** focus wins while someone is in the middle of a task. Wonder leads where they arrive, wait, look around or finish.

Two worked examples:

- **Should this button cast a shadow?** Only if the shadow says something true: this floats above the sky or the chart, and can be pressed. A shadow that only decorates goes.
- **Where should this function live?** Where the thing it acts on already is, so nobody leaves their chart to go looking. It should also be findable by name from search, and never in two places that behave differently.
- **A chart is on screen. What else may show?** Only what serves this look at this chart. One control per job. If an icon and a word do the same thing, the icon is what you see and the words are its accessible name and tooltip. A bare icon with no name fails F6 and Label in Name. A word button beside an icon that already means the same thing is clutter. Advanced switches (nakshatra, mansion kind, varga, label style) sit one tap deeper, not in the same row as the wheel. Chrome floats, translucent, and gets out of the way. Selected state is never colour alone.

## Audit criteria

Cite these by number in reviews, issues and pull requests.

### Focus

| # | Criterion | It fails when |
| :-- | :-- | :-- |
| **F1** | **The goal stays in sight.** Whose chart, which case and which question are visible at every depth. | A screen, sheet or result does not say whose chart it is about or what was asked. |
| **F2** | **The way back is one step and loses nothing.** Returning restores the place, selection, zoom and typed text. | Back resets the view, drops input, or lands somewhere new. |
| **F3** | **Detail and big picture together.** A detail shows where it sits in the whole, and the whole opens into any detail. | A table, list or number has no link to the wheel, sky or timeline it came from, or the reverse. |
| **F4** | **Everything is within reach.** Any function is at most three steps from the chart, also found by search, and always in the same place under the same name. | A function has one hidden entrance, two names, or is missing from search. |
| **F5** | **The next step is obvious.** Each screen has one clear main action. | Several controls compete equally, or the screen ends in a dead end. |
| **F6** | **It works drunk.** Big targets, readable text, plain words. Nothing needs to be remembered, and mistakes can be undone. | A small or crowded target, an icon with no label, a destructive action without undo, a gesture with no visible alternative. |
| **F7** | **Nothing interrupts.** The app speaks up only when it matters to the goal. | A dialog, badge, message or movement takes attention without serving the task. |
| **F8** | **Any technique, freely.** People can switch or combine techniques mid-investigation and carry their chart, date and place along. | Changing technique means picking the chart again or losing settings. |
| **F9** | **The next question comes to you.** What is in view quietly turns one familiar spot (usually the search field) into the most relevant deeper step, one tap away; see *Information flows to you*. | Rich content offers no way deeper except menus; or a suggestion interrupts, moves, competes with others, changes place, or has nothing to do with what is on screen. |
| **F10** | **The chart is the picture.** When a chart is on screen it is the largest thing, the first thing, and the quiet centre. Other options stay available as a thin icon bar, or one level deeper. | Word-buttons, duplicate controls, banners or panels take the space or the first glance that belong to the wheel. |
| **F11** | **As easy as a feed, pointed at the craft.** Moving on is as frictionless as the next song or the next post: one obvious step, in the same place, one tap, free to ignore. That ease leads further into the craft on this chart, never into a longer session for its own sake. | The next step is a menu hunt or a tour; or the ease nags, autoplays, infinite-scrolls, or pulls the person off the chart they came to see. |

### Wonder

| # | Criterion | It fails when |
| :-- | :-- | :-- |
| **W1** | **The sky is real.** Where the sky is shown, it is the true one for that moment and place, shown with care. | Generic stars or space art stands in for the real sky. |
| **W2** | **Beauty means something.** Shadow, glow, colour, depth and motion each tell the truth about something. | An effect is there for decoration, or means different things in different places. |
| **W3** | **Scale can be felt.** The interface lets people feel how large and old the universe is, and how far a search has looked. | Vast distances, ages or results appear as bare numbers. |
| **W4** | **People are people.** A chart belongs to someone loved, met or remembered: a name, a face, a relationship. | A person is presented as a record, file, row or ID. |
| **W5** | **The words carry the mood.** Clear, calm, warm and exact. | Internal names, error codes, jargon without help, or hype reach the user. |
| **W6** | **The quiet moments count.** First run, empty, loading, finished and error states belong to the same world, and say what to do next. | A bare spinner, "No data", or a raw error. |
| **W7** | **Anyone can join in.** A newcomer, a sceptic or a friend handed the phone gets something fun and shareable in the first minute, without belief, study or an account. | The first screens need jargon, assume faith, feel solemn or exclusive, or bury the fun under the depth. |

Focus and wonder must reach everyone. A screen that has them by sight but not through a screen reader, with large text, reduced motion, high contrast or a weak device, fails the criterion it misses.

### How bad is it?

- **Breaks the mood:** someone loses their goal, their work or their way, or is shown something untrue.
- **Weakens it:** they get there, but with effort, distraction or coldness.
- **Polish:** a chance to bring more focus or wonder.

A finding names the criterion, the file and line, what the person experiences, and the smallest change that fixes it.

The first audit is in [PRIMAL_COMPUTING_AUDIT.md](PRIMAL_COMPUTING_AUDIT.md); the information-flow (F9) audit is in [INFO_FLOW_AUDIT.md](INFO_FLOW_AUDIT.md).

## Related documents

[PRODUCT.md](../PRODUCT.md) says who PARABOLA is for. [MOBILE_INTERACTION_SPECIFICATION.md](MOBILE_INTERACTION_SPECIFICATION.md) and [FEATURE_PINNING_AND_DISCOVERY.md](FEATURE_PINNING_AND_DISCOVERY.md) cover layout and finding functions. [UI_DESIGN_REVIEW.md](UI_DESIGN_REVIEW.md) covers type, spacing and colour.
