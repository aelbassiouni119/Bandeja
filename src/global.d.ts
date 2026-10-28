export {};
declare global {
  interface Window {
    /** Set by the inline launch animation in index.html. */
    __splashDone?: () => void;
    /** Dev only (?render=1): draw welcome slide i at clock t. See src/intro/Intro.tsx. */
    __introRender?: (i: number, t: number) => void;
  }
}
