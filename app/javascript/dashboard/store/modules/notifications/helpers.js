const INBOX_SORT_OPTIONS = {
  newest: 'desc',
  oldest: 'asc',
};

// Same order as the server: last activity first, creation as fallback.
const activityOf = notification =>
  notification.last_activity_at || notification.created_at;

const sortConfig = {
  newest: (a, b) => activityOf(b) - activityOf(a),
  oldest: (a, b) => activityOf(a) - activityOf(b),
};

export const sortComparator = (a, b, sortOrder) => {
  const sortDirection = INBOX_SORT_OPTIONS[sortOrder];
  if (sortOrder === 'newest' || sortOrder === 'oldest') {
    return sortConfig[sortOrder](a, b, sortDirection);
  }
  return 0;
};
