// The API explains in the person's language what Meta did not accept.
export const errorText = (error, fallback) =>
  error?.response?.data?.error || error?.response?.data?.message || fallback;

export const NO_PERMISSION = 'permission';

// What SyncNotice shows: the reason and its code, such as NO_PERMISSION.
export const failureOf = (error, fallback) => ({
  text: errorText(error, fallback),
  code: error?.response?.data?.code,
});
