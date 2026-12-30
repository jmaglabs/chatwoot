// What only a post to Google Business has (publication.google_post): the same
// names as Social::GooglePost. The dates are the ones of the business, without
// a timezone: "2026-12-30T14:30".
const STANDARD = 'standard';
export const EVENT = 'event';
export const OFFER = 'offer';
export const TOPICS = [STANDARD, EVENT, OFFER];

export const CALL = 'call';
export const ACTIONS = ['book', 'order', 'shop', 'learn_more', 'sign_up', CALL];

export const TITLE_LIMIT = 58;

export const emptyGooglePost = () => ({
  topic: STANDARD,
  action: '',
  action_url: '',
  title: '',
  starts_at: '',
  ends_at: '',
  coupon: '',
  redeem_url: '',
  terms: '',
});

// What is only for Google has an editor of its own. A draft may still have no
// network.
export const isGooglePost = ({ google_post: post, targets }) =>
  [EVENT, OFFER].includes(post?.topic) ||
  (targets.length
    ? targets.every(({ network }) => network === 'google')
    : Boolean(Object.keys(post || {}).length));

// Only what Google shows of it, as Social::GooglePost sends it: the link of a
// post without a chosen button becomes one.
export const shownOnGoogle = (post, link) => {
  const { topic, action, action_url: url } = { ...emptyGooglePost(), ...post };
  const { title, starts_at, ends_at, coupon, redeem_url, terms } = post || {};
  return {
    topic,
    ...(topic !== STANDARD && { title, starts_at, ends_at }),
    ...(topic === OFFER
      ? { coupon, redeem_url, terms }
      : {
          action: action || (link ? 'learn_more' : ''),
          action_url: action === CALL ? '' : url || (action ? '' : link),
        }),
  };
};

// The words that tell one publication from the others.
export const headlineOf = ({ google_post: post, caption, link }) =>
  shownOnGoogle(post).title || caption || link;
