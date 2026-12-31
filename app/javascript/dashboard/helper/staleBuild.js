// Each screen is a file of its own, and publishing a new version removes the
// files of the old one: a tab opened before cannot open a screen it had not
// visited yet, and the tap on the menu does nothing. The address is then loaded
// in full, which brings the new version.

// What each browser says when the file of a screen does not load.
const MISSING_FILE_ERRORS = [
  /failed to fetch dynamically imported module/i, // Chrome
  /importing a module script failed/i, // Safari
  /is not a valid javascript mime type/i, // Safari, error page sent as script
  /error loading dynamically imported module/i, // Firefox
  /unable to preload css/i, // Vite
];

export const isMissingFileError = error =>
  MISSING_FILE_ERRORS.some(pattern => pattern.test(error?.message || ''));

const STORAGE_KEY = 'reloadedForNewVersion';
// A screen that still fails right after a reload is not an old version.
const RETRY_AFTER_MS = 60 * 1000;

const reloadedJustNow = path => {
  const last = JSON.parse(window.sessionStorage.getItem(STORAGE_KEY));
  return last?.path === path && Date.now() - last.at < RETRY_AFTER_MS;
};

const isServerUp = async () => {
  try {
    return (await fetch('/health', { cache: 'no-store' })).ok;
  } catch (error) {
    return false;
  }
};

export const reloadOnMissingFile = (router, { isInCall, onInCall, onFail }) => {
  router.onError(async (error, to) => {
    if (!isMissingFileError(error)) return;
    // Loading the page again would hang up.
    if (isInCall()) {
      onInCall();
      return;
    }
    // Without a connection the reload would trade the app for an error page.
    // The session storage is what stops a loop: without it, no reload.
    try {
      if (reloadedJustNow(to.fullPath) || !(await isServerUp())) {
        onFail();
        return;
      }
      window.sessionStorage.setItem(
        STORAGE_KEY,
        JSON.stringify({ path: to.fullPath, at: Date.now() })
      );
    } catch (storageError) {
      onFail();
      return;
    }
    window.location.assign(to.fullPath);
  });
};
