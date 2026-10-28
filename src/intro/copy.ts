// Every word on the welcome slides, in one place so it can be translated later.
// A headline is split into [before, highlighted, after]; the highlighted part gets the red swipe.

export type Role = 'player' | 'coach' | 'desk';

export type SlideCopy = { eyebrow: string; headline: [string, string, string]; sentence: string; label: string };

export const COPY = {
  brand: 'Bandeja',
  skip: 'Skip',
  next: 'Next',
  continue: 'Continue to sign in',
  close: 'Close',
  carousel: 'Welcome to Bandeja',
  slideOf: (n: number, of: number) => `${n} of ${of}`,
  goTo: (n: number) => `Go to slide ${n}`,
  replay: 'Replay intro',
  replayHint: 'The short tour new people see before they sign in.',
  slides: {
    welcome: { eyebrow: 'Padel', headline: ['Coach, play and organise, ', 'all in one place', ''], sentence: 'Bandeja brings players, coaches and the front desk together.',
      label: 'A padel ball bounces off the glass on a court and turns into the Bandeja logo.' },
    calendar: { eyebrow: 'For coaches', headline: ['Your hours, ', 'your call', ''], sentence: 'Open the times that suit you. Players request them, and you confirm.',
      label: 'A coach adds a time of their choice, releases it to players, and confirms one of two requests; the other player is told.' },
    request: { eyebrow: 'For players', headline: ['', 'Request', ' a time'], sentence: "Pick a time your coach offered. You'll see right away whether you got it.",
      label: 'A player taps Request on an offered time, then an update says the coach confirmed it.' },
    together: { eyebrow: 'For players', headline: ['Bring your ', 'partners', ''], sentence: 'Invite players, add a guest, or leave a seat for anyone to join.',
      label: 'A player invites another player, lets anyone join the last seat, sends the request, and someone joins that seat.' },
    review: { eyebrow: 'For coaches and players', headline: ['Every session, ', 'reviewed', ''], sentence: 'Coaches review in a few taps; players see their progress.',
      label: 'A coach taps a short review together and raises the level a notch, and the player sees it with a tip and the new level.' },
    courts: { eyebrow: 'For the front desk', headline: ['Every court, ', 'in one view', ''], sentence: "Rent courts to walk-ins and see every coach's sessions. Nothing can clash.",
      label: 'The front desk rents a court to a walk-in; a taken court is refused, so sessions and rentals never overlap.' },
    install: { eyebrow: 'Install', headline: ['Put it on your ', 'home screen', ''], sentence: 'iPhone: Share → Add to Home Screen. Android: menu → Install app.',
      label: 'In Safari, Share then Add to Home Screen puts the Bandeja icon on the home screen.' },
    choose: { eyebrow: 'Get started', headline: ['How do you use ', 'Bandeja?', ''], sentence: 'Pick one to see how to get in.', label: '' },
  } satisfies Record<string, SlideCopy>,
  roles: {
    player: { title: 'Player', line: 'Book sessions and follow your progress.', hint: 'Sign in or create an account with the email your coach added.' },
    coach: { title: 'Coach', line: 'Run your calendar, players and reviews.', hint: 'Create an account or sign in with the email you were invited with.' },
    desk: { title: 'Front desk', line: 'Manage courts, rentals and session moves. Nothing clashes.', hint: 'The desk admin adds your email. Then create an account with it.' },
  } satisfies Record<Role, { title: string; line: string; hint: string }>,
};

export type SlideKey = keyof typeof COPY.slides;
