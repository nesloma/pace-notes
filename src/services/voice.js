/** Speaks one phrase at a time. The drive engine decides what is worth saying, and when a busy voice must be stuck. */
export class Voice {
  #enabled = true;
  #speaking = null; // keeps the utterance alive; iOS drops the end event otherwise

  get enabled() {
    return this.#enabled;
  }

  set enabled(value) {
    this.#enabled = Boolean(value);
    if (!this.#enabled) this.stop();
  }

  get busy() {
    return this.#speaking !== null;
  }

  /** iOS only allows speech after a tap has started some. Call from a tap. */
  unlock() {
    this.#speak(" ", 0);
  }

  say(text) {
    if (!this.#enabled) return;
    if (this.busy) {
      // Whatever is still going on is stuck, and would hold up all that follows.
      this.stop();
      globalThis.speechSynthesis?.resume();
    }
    this.#speak(text, 1);
  }

  stop() {
    this.#speaking = null;
    globalThis.speechSynthesis?.cancel();
  }

  #speak(text, volume) {
    if (!globalThis.speechSynthesis) return;
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = "en-US";
    utterance.rate = 1.15;
    utterance.volume = volume;
    utterance.onend = utterance.onerror = () => {
      if (this.#speaking === utterance) this.#speaking = null;
    };
    this.#speaking = utterance;
    speechSynthesis.speak(utterance);
  }
}
