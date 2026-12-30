// The demo club's calendar.
//
// Season totals, leaderboards and monthly attendance start again on January
// 1, so early in the year a club looks empty. From January 1 to March 14 the
// demo therefore shows early December (on the right day of the week);
// the rest of the year it shows today.

const DAY = 86400000;

/** How many milliseconds to add to the real time. */
export function demoOffset(now = new Date()) {
  const early = now.getMonth() < 2 || (now.getMonth() === 2 && now.getDate() < 15);
  if (!early) return 0;
  const noon = (y, m, d) => Date.UTC(y, m, d, 12);
  const today = noon(now.getFullYear(), now.getMonth(), now.getDate());
  const target = noon(now.getFullYear() - 1, 11, 10); // the week up to December 10
  return -Math.ceil((today - target) / (7 * DAY)) * 7 * DAY;
}

/** Makes `new Date()` and `Date.now()` in this window or worker use it. */
export function setClock(scope, offset) {
  if (!offset) return;
  const Real = scope.Date;
  scope.Date = class Date extends Real {
    constructor(...args) {
      if (args.length) super(...args);
      else super(Real.now() + offset);
    }
    static now() {
      return Real.now() + offset;
    }
  };
}
