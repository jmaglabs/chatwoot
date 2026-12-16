const UNPROCESSABLE = 422;

// Text for a failed Webmail request. Validation errors of the Webmail API
// (422 with `error`) are already translated for the user, so they are shown
// as they come. Anything else (not found, no access, server failure) carries a
// technical English text, so the given fallback is used instead.
export const serverErrorMessage = (error, fallback = '') => {
  const response = error?.response;
  if (response?.status !== UNPROCESSABLE) return fallback;
  const message = response.data?.error;
  return typeof message === 'string' && message.trim() ? message : fallback;
};
