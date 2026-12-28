// The API explains in the person's language what Instagram did not accept.
export const errorText = (error, fallback) =>
  error?.response?.data?.error || fallback;
