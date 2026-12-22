// Turns corners into words. Wording describes the road's shape only; nothing
// here may suggest a speed, grip or hazard.

export const WORDINGS = ["numeric", "descriptive"];

const GRADE_WORDS = ["very tight", "tight", "medium", "open", "gentle", "very gentle"];
export const INTO = 20; // metres of road between corners that run into each other
const AND = 50;

// Speech estimate, for a brisk synthetic voice.
const SPEECH_START = 0.3; // seconds
const SPEECH_SYLLABLE = 0.22;
const SPEECH_COMMA = 0.15;

/** One corner's note. The brief form is only direction plus the tightest grade, or the shape. */
export function noteFor(corner, wording, { brief = false } = {}) {
  const descriptive = wording === "descriptive";
  const gradeText = (grade) => (descriptive ? GRADE_WORDS[grade - 1] : String(grade));
  const words = [corner.dir === "L" ? "left" : "right"];
  if (brief) return `${words[0]} ${corner.shape ?? gradeText(corner.tightGrade)}`;

  words.push(corner.shape ?? gradeText(corner.grade));
  if (corner.change) {
    words.push(corner.change.kind);
    if (descriptive) words.push("to");
    words.push(gradeText(corner.change.grade));
  }
  if (corner.long) words.push("long");
  const note = words.join(" ");
  return corner.remark ? `${note}, ${corner.remark}` : note;
}

/** Several corners in one breath, linked by the road between them. */
export function phraseFor(corners, wording, { brief = false } = {}) {
  let text = "";
  corners.forEach((corner, i) => {
    if (i > 0) {
      const previous = corners[i - 1];
      const link = linkFor(corner.entry - previous.exit);
      const pause = !brief && previous.remark && !link.startsWith(",");
      text += pause ? `,${link}` : link;
    }
    text += noteFor(corner, wording, { brief });
  });
  return text;
}

// Distances sit between commas so that a voice cannot run "left 4" and "150"
// together into one number.
function linkFor(gap) {
  if (gap <= INTO) return " into ";
  if (gap <= AND) return " and ";
  const step = gap < 100 ? 10 : 50;
  return `, ${Math.round(gap / step) * step}, `;
}

/** Roughly how long a voice takes to say `text`, in seconds. */
export function speechSeconds(text) {
  const words = text.match(/\d+|[^\s\d,]+/g) ?? [];
  if (!words.length) return 0;
  const commas = text.split(",").length - 1;
  let syllables = 0;
  for (const word of words) {
    syllables += /^\d/.test(word) ? numberSyllables(word) : wordSyllables(word);
  }
  return SPEECH_START + syllables * SPEECH_SYLLABLE + commas * SPEECH_COMMA;
}

function wordSyllables(word) {
  const vowels = word.toLowerCase().replace(/([^aeiouyl])e$/, "$1").match(/[aeiouy]+/g);
  // Length is the fallback for scripts and abbreviations without these vowels.
  return Math.max(1, vowels ? vowels.length : 0, Math.floor(word.length / 5));
}

/** "150" is "one hundred fifty": five syllables. */
function numberSyllables(digits) {
  if (digits.length > 4) return digits.length;
  const n = Number(digits);
  if (n === 0) return 2;
  const digit = (place) => Math.floor(n / place) % 10;
  return (
    (digit(1000) ? 3 : 0) + (digit(100) ? 3 : 0) + (digit(10) ? 2 : 0) + (digit(1) ? 1 : 0)
  );
}
