import GoogleBusinessAPI from 'dashboard/api/googleBusiness';

export const PROFILE_TABS = ['ai', 'old_reviews', 'connection'];

export const isRefused = connection => connection.token_status !== 'ok';

// Why the reviews of a profile cannot be read or answered now, or ''.
export const profileProblem = (t, connection, profile) => {
  if (isRefused(connection)) return t('GOOGLE_BUSINESS.PROBLEMS.REFUSED');
  if (connection.profiles_to_check)
    return t('GOOGLE_BUSINESS.PROBLEMS.TO_CHECK');
  if (profile.lost) return t('GOOGLE_BUSINESS.PROBLEMS.LOST');
  return profile.reviews_error || '';
};

// Who entered and when.
export const loginText = (t, locale, connection) => {
  const { connected_at: connectedAt, connected_by: name } = connection;
  if (!connectedAt) return '';
  const date = new Intl.DateTimeFormat(
    String(locale || 'en').replace('_', '-'),
    { dateStyle: 'short', timeStyle: 'short' }
  ).format(new Date(connectedAt));
  return name
    ? t('GOOGLE_BUSINESS.LOGIN.CONNECTED_BY', { date, name })
    : t('GOOGLE_BUSINESS.LOGIN.CONNECTED_AT', { date });
};

// Leaves for the Google page that asks for the permission.
export const enterWithGoogle = async target => {
  const { data } = await GoogleBusinessAPI.authorize(target);
  window.location.assign(data.url);
};
