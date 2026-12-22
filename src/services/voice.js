/** Speaks one phrase at a time. The drive engine decides what is worth saying. */
export class Voice {
  #enabled = true;
  #speaking = null; // keeps the utterance alive; iOS drops the end event otherwise
  #deadline = 0;

  get enabled() {
    return this.#enabled;
  }

  set enabled(value) {
    this.#enabled = Boolean(value);
    if (!this.#enabled) this.stop();
  }

  get busy() {
    // If the browser never reports the end, do not stay silent forever.
    return this.#speaking !== null && performance.now() < this.#deadline;
  }

  /** iOS only allows speech after a tap has started some. Call from a tap. */
  unlock() {
    if (!globalThis.speechSynthesis) return;
    const silent = new SpeechSynthesisUtterance(" ");
    silent.volume = 0;
    speechSynthesis.speak(silent);
  }

  say(text) {
    if (!this.#enabled || !globalThis.speechSynthesis) return;
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = "en-US";
    utterance.rate = 1.15;
    utterance.onend = utterance.onerror = () => {
      if (this.#speaking === utterance) this.#speaking = null;
    };
    this.#speaking = utterance;
    this.#deadline = performance.now() + 2_500 + text.length * 90;
    speechSynthesis.speak(utterance);
  }

  stop() {
    this.#speaking = null;
    globalThis.speechSynthesis?.cancel();
  }
}
