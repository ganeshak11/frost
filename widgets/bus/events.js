// Reads an event typed in plain words. Used by the calendar and by Spotlight's "add".
//   read("tomorrow 5pm Dentist", today) -> { date: "2026-12-25", time: "17:00", title: "Dentist", repeat: "", kind: "" }
// Dates: today, tomorrow, fri / next fri / every fri, 25 dec [2027], dec 25, 25/12[/2026] (day first), 2026-12-25, in 3 days.
// Times: 5pm, 5:30 pm, 17:00, 9.30, noon, 5-6pm, in 20 min. At the front or at the end; anything else is the title.
.pragma library

const DAYS = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
const MONTHS = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
const D = "(sun(?:day)?|mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:r(?:s(?:day)?)?)?|fri(?:day)?|sat(?:urday)?)"
const M = "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"

function pad(n) { return String(n).padStart(2, "0") }
function key(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) }
function month(w) { return MONTHS.findIndex(m => m.startsWith(w.toLowerCase().slice(0, 3))) }
function day(w) { return DAYS.findIndex(m => m.startsWith(w.toLowerCase().slice(0, 3))) }
function plus(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }
function valid(y, m, d) { const t = new Date(y, m, d); return t.getMonth() === m && t.getDate() === d ? t : null }
function clock(h, mi, ap) {                 // -> "17:00", or null when that isn't a time
    h = +h; mi = +(mi || 0); ap = (ap || "").toLowerCase()[0]
    if (ap && (h < 1 || h > 12)) return null
    if (ap === "p" && h < 12) h += 12
    if (ap === "a" && h === 12) h = 0
    return h < 24 && mi < 60 ? pad(h) + ":" + pad(mi) : null
}

// [pattern, fn(match, now) -> what it says, or null when it doesn't fit after all]
const WORDS = [
    ["(\\d{4})-(\\d{1,2})-(\\d{1,2})", (m) => { const d = valid(+m[1], m[2] - 1, +m[3]); return d && { day: d } }],
    ["(\\d{1,2})[\\/.-](\\d{1,2})[\\/.-](\\d{4})", (m) => { const d = valid(+m[3], m[2] - 1, +m[1]); return d && { day: d } }],
    ["(\\d{1,2})\\/(\\d{1,2})", (m, n) => { const d = valid(n.getFullYear(), m[2] - 1, +m[1]); return d && { day: d, noYear: true } }],
    ["(\\d{1,2})(?:st|nd|rd|th)?(?: of)? " + M + "(?:,? (\\d{4}))?", (m, n) => { const d = valid(+(m[3] || n.getFullYear()), month(m[2]), +m[1]); return d && { day: d, noYear: !m[3] } }],
    [M + " (\\d{1,2})(?:st|nd|rd|th)?(?:,? (\\d{4}))?(?![:.\\d])", (m, n) => { const d = valid(+(m[3] || n.getFullYear()), month(m[1]), +m[2]); return d && { day: d, noYear: !m[3] } }],
    ["today", (m, n) => ({ day: n })], ["tonight", (m, n) => ({ day: n, time: "20:00", soft: true })],
    ["day after tomorrow", (m, n) => ({ day: plus(n, 2) })], ["(?:tomorrow|tmrw|tmw)", (m, n) => ({ day: plus(n, 1) })],
    ["every " + D, (m, n) => ({ day: plus(n, (day(m[1]) - n.getDay() + 7) % 7), repeat: "weekly" })],
    ["next week", (m, n) => ({ day: plus(n, 7) })],
    ["next " + D, (m, n) => ({ day: plus(n, (day(m[1]) - n.getDay() + 7) % 7 || 7) })],
    ["(?:this )?" + D, (m, n) => ({ day: plus(n, (day(m[1]) - n.getDay() + 7) % 7) })],
    ["(?:every week|weekly)", () => ({ repeat: "weekly" })], ["(?:every month|monthly)", () => ({ repeat: "monthly" })], ["(?:every year|yearly|annually)", () => ({ repeat: "yearly" })],
    ["in (\\d{1,3}|an?|one|two|three) (min(?:ute)?s?|h(?:ou)?rs?|days?|weeks?|months?)", (m, n) => {
        const c = { a: 1, an: 1, one: 1, two: 2, three: 3 }[m[1].toLowerCase()] || +m[1], u = m[2].toLowerCase()
        if (u.startsWith("mo")) return { day: new Date(n.getFullYear(), n.getMonth() + c, n.getDate()) }
        if (u.startsWith("d") || u.startsWith("w")) return { day: plus(n, c * (u[0] === "w" ? 7 : 1)) }
        const t = new Date(n.getTime() + c * (u.startsWith("h") ? 3600000 : 60000)); return { day: t, time: pad(t.getHours()) + ":" + pad(t.getMinutes()) }
    }],
    ["noon", () => ({ time: "12:00" })], ["midnight", () => ({ time: "00:00" })],
    ["(\\d{1,2})(?:[:.](\\d{2}))?\\s?(am|pm)?\\s?(?:-|–|to)\\s?\\d{1,2}(?:[:.]\\d{2})?\\s?(am|pm)", (m) => { const t = clock(m[1], m[2], m[3] || m[4]); return t && { time: t } }],
    ["(\\d{1,2})(?:[:.](\\d{2}))?\\s?(am|pm)", (m) => { const t = clock(m[1], m[2], m[3]); return t && { time: t } }],
    ["(\\d{1,2})[:.](\\d{2})", (m) => { const t = clock(m[1], m[2]); return t && { time: t } }]
]
const FRONT = WORDS.map(w => new RegExp("^(?:on |at |from |@ ?)?" + w[0] + "(?=$|[\\s,:;-])[\\s,:;-]*", "i"))
const BACK = WORDS.map(w => new RegExp("[\\s,]+(?:on |at |from |@ ?)?" + w[0] + "$", "i"))

function read(text, now, chosen) {
    let s = String(text || "").trim().replace(/\s+/g, " ")
    const got = {}
    for (let again = true; again;) {
        again = false
        for (let i = 0; i < WORDS.length && !again; i++) {
            for (const re of [FRONT[i], BACK[i]]) {
                const m = s.match(re); if (!m || m[0].length >= s.length) continue
                if (re === BACK[i] && /\b(with|and|the|of|to|for)$/i.test(s.slice(0, m.index))) continue       // "Lunch with Sun"
                const w = WORDS[i][1](m, now); if (!w) continue
                if ((w.day && got.day) || (w.time && got.time && !got.soft) || (w.repeat && got.repeat)) continue      // said already: the rest is the title
                if (w.time && got.time && got.soft) got.soft = false
                Object.assign(got, w, w.soft ? {} : w.time ? { soft: false } : {})
                s = re === FRONT[i] ? s.slice(m[0].length) : s.slice(0, m.index); s = s.trim(); again = true; break
            }
        }
    }
    if (!s || !/[^\s\d:.,-]/.test(s) || FRONT.some(re => (s.match(re) || [""])[0].length === s.length)) return null      // only a date: no event
    let repeat = got.repeat || "", kind = ""
    if (/b'?day|birthday/i.test(s)) { repeat = repeat || "yearly"; kind = "birthday" } else if (/anniversary/i.test(s)) { repeat = repeat || "yearly"; kind = "anniversary" }
    let d = got.day || chosen || now
    if (got.noYear && repeat !== "yearly" && key(d) < key(now)) d = valid(d.getFullYear() + 1, d.getMonth(), d.getDate()) || d
    // only a time, and it has already gone by today: tomorrow is meant
    if (!got.day && got.time && key(d) === key(now) && got.time < pad(now.getHours()) + ":" + pad(now.getMinutes())) d = plus(d, 1)
    return { date: key(d), time: got.time || "", title: s[0].toUpperCase() + s.slice(1), repeat: repeat, kind: kind }
}

// "10", "10 tea", "1h30", "90s eggs", "1:30" -> { seconds, label }
function readTimer(text) {
    const s = String(text || "").trim()
    let m = s.match(/^(\d{1,3}):(\d{2})(?:\s+(.*))?$/)
    if (m) return +m[1] * 60 + +m[2] > 0 ? { seconds: +m[1] * 60 + +m[2], label: (m[3] || "").trim() } : null
    m = s.match(/^(?:(\d{1,2})\s?h(?:ours?|rs?)?\s?)?(?:(\d{1,3})\s?(?:m(?:in(?:ute)?s?)?)?(?![\da-z]))?\s?(?:(\d{1,4})\s?s(?:ec(?:ond)?s?)?(?![a-z]))?\s*(.*)$/i)
    if (!m) return null
    const n = (+m[1] || 0) * 3600 + (+m[2] || 0) * 60 + (+m[3] || 0)
    return n > 0 && n <= 86400 ? { seconds: n, label: (m[4] || "").replace(/^(for|to)\s+/i, "").trim() } : null
}
