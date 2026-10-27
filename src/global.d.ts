export {};
declare global {
  interface Window {
    /** Set by the inline launch animation in index.html. */
    __splashDone?: () => void;
  }
}
