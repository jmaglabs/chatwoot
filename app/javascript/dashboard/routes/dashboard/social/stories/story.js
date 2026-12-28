const DAY = 24 * 3600;

// Where a story is on the network: its link works while it is up, for a day.
export const linkOf = ({ permalink, published_at: publishedAt }) =>
  publishedAt > Date.now() / 1000 - DAY ? permalink : null;

export const isStory = ({ kind }) => kind === 'story';
