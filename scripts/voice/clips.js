// What George is asked to read, and which part of each reading is kept. Keys are the engine's own words.
//
// A note is read whole, and twice: closing, as at the end of a phrase or before a pause, where the voice falls;
// and running (key ends in "+"), as when another word follows at once, where it stays up. The running ones, the
// distances and the little words are cut out of phrases, since a word read on its own sounds like a list.

const WORDS = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"];
const DESCRIBED = ["", "very tight", "tight", "medium", "open", "gentle", "very gentle"];
const TENS = { 50: "fifty", 60: "sixty", 70: "seventy", 80: "eighty", 90: "ninety" };
const GRADES = [1, 2, 3, 4, 5, 6];
const DISTANCES = [50, 60, 70, 80, 90, ...Array.from({ length: 19 }, (_, i) => 100 + 50 * i)];
const SINGLE = ["crest", "bump", "narrow", "don’t cut", "junction"]; // these are also the editor's remarks
const FOLLOWED = "into right three";
const TURNS = [
  ...["turn", "turn sharp", "bear", "keep", "exit"].flatMap((turn) => [`${turn} left`, `${turn} right`]),
  "take the exit", "straight on", "turn around",
  ...["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"].map((number) => `${number} exit`),
];
/** What may follow "into" or "and", up to its first word. */
const LINKED = [
  "left four", "right four", "crest", "turn left", "bear left", "keep left", "exit left", "take the exit", "straight on",
  "roundabout", "finish",
];

// Spelled for the ear: he swallows half of a plain "hairpin", and an "and" of a tenth of a second is easily missed.
// The readings were checked with a transcriber, in whole phrases: do that again after a change here.
const SPELLED = { hairpin: "hair-pin", and: "annd", "don’t": "don't" };

/** [key, words] of every note without a crest or a remark. */
function notes(wording) {
  const words = wording === "numeric" ? WORDS : DESCRIBED;
  const say = (grade) => (wording === "numeric" ? grade : words[grade]);
  const to = wording === "numeric" ? "" : "to ";
  const bodies = [
    ...GRADES.map((grade) => [`${say(grade)}`, words[grade]]),
    ["hairpin", "hairpin"],
    ["square", "square"],
    ...GRADES.flatMap((from) => GRADES.filter((grade) => grade !== from).map((grade) => {
      const kind = grade < from ? "tightens" : "opens";
      return [`${say(from)} ${kind} ${to}${say(grade)}`, `${words[from]} ${kind} ${to}${words[grade]}`];
    })),
  ];
  return ["left", "right"].flatMap((dir) => bodies.flatMap(([key, body]) =>
    ["", " long"].map((long) => [`${dir} ${key}${long}`, `${dir} ${body}${long}`])));
}

/** The longest notes, seldom followed by another word at once: they make do with the closing form, to save space. */
const isRare = (key) => / to /.test(key);

/** As co-drivers say them: "one fifty", not "one hundred and fifty". */
function spoken(metres) {
  if (metres === 1000) return "one thousand";
  return TENS[metres] ?? `${WORDS[Math.floor(metres / 100)]} ${TENS[metres % 100] ?? "hundred"}`;
}

function sentence(words) {
  const text = words.replace(/[a-z’]+/g, (word) => SPELLED[word] ?? word);
  return text[0].toUpperCase() + text.slice(1);
}

/**
 * { key, text, from?, until?, runsOn? }: read `text` and keep the part from where the clip `from` starts to where
 * the clip `until` starts, or all of it. If it runs on, another word follows at once; if not, there is a pause.
 * A ruler is only there for finding such places, and is not kept.
 */
export function clips() {
  // With a full stop "left four" ends as "left fall".
  const closing = (key, words) => ({ key, text: `${sentence(words)}${/^\w+ four$/.test(words) ? "," : "."}` });
  const running = (key, words) => (
    { key: `${key}+`, text: `${sentence(words)} ${FOLLOWED}.`, until: `=${FOLLOWED}`, runsOn: true });
  const ruler = (words) => ({ key: `=${words}`, text: `${sentence(words)}.`, isRuler: true });
  const links = ["into", "and"].flatMap((link) =>
    LINKED.map((next) => [`${link} ${next.split(" ")[0]}`, `${link} ${next}`, next]));
  const all = [
    ...[FOLLOWED, ...SINGLE, ...LINKED.filter((words) => words !== "crest"), "bear right", "over crest", "right three"].map(ruler),
    ...links.map(([, words]) => ruler(words)),
    closing("notes ready", "notes ready"),
    closing("new route", "new route"),
    // Alone he says "crest-uh" and "bum".
    ...SINGLE.map((words) => ({ key: words, text: `Left four. ${sentence(words)}.`, from: `=${words}` })),
    { ...running("crest", "left three over crest"), from: "=crest" },
    { ...closing("over crest", "left three over crest"), from: "=over crest" },
    { ...running("over crest", "left three over crest"), from: "=over crest" },
    ...DISTANCES.map((metres) => (
      { ...closing(String(metres), `${spoken(metres)}, right three`), until: "=right three" })),
    // Early word of a turn: "in 300, turn left".
    ...DISTANCES.filter((metres) => metres >= 100).map((metres) => (
      { ...closing(`in ${metres}`, `in ${spoken(metres)}, right three`), until: "=right three" })),
    closing("roundabout", "roundabout"),
    // Alone he says "finergy", and swallows the b of "bear".
    ...["finish", "bear left", "bear right"].map((words) => (
      { key: words, text: `In two hundred, ${sentence(words).toLowerCase()}.`, from: `=${words}` })),
    ...TURNS.flatMap((words) => [...(words.startsWith("bear") ? [] : [closing(words, words)]), running(words, words)]),
    ...["numeric", "descriptive"].flatMap(notes).flatMap(([key, words]) =>
      isRare(key) ? [closing(key, words)] : [closing(key, words), running(key, words)]),
    ...links.map(([key, words, next]) => (
      { ...closing(key, `left three ${words}`), from: `=${words}`, until: `=${next}`, runsOn: true })),
  ];
  // Both wordings share the hairpins and the squares.
  return [...new Map(all.map((clip) => [clip.key, clip])).values()];
}

/** The keys of the clips that together say `text`, found as in Clips.swift, or null if a word has none. */
export function split(text, list) {
  const keys = [];
  for (const part of text.toLowerCase().replaceAll("'", "’").split(",")) {
    const words = part.split(" ").filter(Boolean);
    while (words.length) {
      const link = /^(into|and)$/.test(words[0]);
      let count = link ? 2 : words.length;
      while (count > 0 && !list[words.slice(0, count).join(" ")]) count = link ? 0 : count - 1;
      if (!count) return null;
      const key = words.slice(0, count).join(" ");
      words.splice(0, link ? 1 : count);
      keys.push(!link && words.length && list[`${key}+`] ? `${key}+` : key);
    }
  }
  return keys;
}
