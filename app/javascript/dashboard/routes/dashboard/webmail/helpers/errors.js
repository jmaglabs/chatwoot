const UNPROCESSABLE = 422;

// Text for a failed Webmail request. Validation errors of the Webmail API
// (422 with `error`, or `message` when the record itself is refused, as for a
// contact in the blacklist) are already translated for the user, so they are shown
// as they come. Anything else (not found, no access, server failure) carries a
// technical English text, so the given fallback is used instead.
export const serverErrorMessage = (error, fallback = '') => {
  const response = error?.response;
  if (response?.status !== UNPROCESSABLE) return fallback;
  const message = response.data?.error || response.data?.message;
  return typeof message === 'string' && message.trim() ? message : fallback;
};

// A failed download brings its JSON answer inside a file.
export const blobErrorMessage = async (error, fallback = '') => {
  const response = error?.response;
  if (!(response?.data instanceof Blob)) return fallback;
  try {
    const data = JSON.parse(await response.data.text());
    return serverErrorMessage({ response: { ...response, data } }, fallback);
  } catch (parseError) {
    return fallback;
  }
};
