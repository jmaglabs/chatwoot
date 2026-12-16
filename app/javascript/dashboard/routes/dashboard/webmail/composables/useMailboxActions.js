import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WebmailAPI from 'dashboard/api/webmail';
import { serverErrorMessage } from '../helpers/errors';

// Confirmation shown after each action (pluralized by the number of emails).
export const ACTION_DONE_KEYS = {
  archive: 'WEBMAIL.ACTION_DONE.ARCHIVE',
  unarchive: 'WEBMAIL.ACTION_DONE.UNARCHIVE',
  trash: 'WEBMAIL.ACTION_DONE.TRASH',
  restore: 'WEBMAIL.ACTION_DONE.RESTORE',
  spam: 'WEBMAIL.ACTION_DONE.SPAM',
  not_spam: 'WEBMAIL.ACTION_DONE.NOT_SPAM',
  read: 'WEBMAIL.ACTION_DONE.READ',
  unread: 'WEBMAIL.ACTION_DONE.UNREAD',
  star: 'WEBMAIL.ACTION_DONE.STAR',
  unstar: 'WEBMAIL.ACTION_DONE.UNSTAR',
  add_labels: 'WEBMAIL.ACTION_DONE.ADD_LABELS',
  remove_labels: 'WEBMAIL.ACTION_DONE.REMOVE_LABELS',
};

// Runs a bulk action (archive, trash, read, star, labels…) on one or more
// threads and tells the user how it went. Returns true when it worked.
export const useMailboxActions = () => {
  const { t } = useI18n();
  const isRunning = ref(false);

  const runAction = async (
    { ids = [], action, labels } = {},
    { notify = true } = {}
  ) => {
    if (!ids.length || !action) return false;

    isRunning.value = true;
    try {
      await WebmailAPI.bulkUpdate({ ids, action, labels });
      const doneKey = ACTION_DONE_KEYS[action];
      if (notify && doneKey) {
        // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
        useAlert(t(doneKey, ids.length));
      }
      return true;
    } catch (error) {
      useAlert(serverErrorMessage(error, t('WEBMAIL.ACTIONS.ERROR')));
      return false;
    } finally {
      isRunning.value = false;
    }
  };

  return { isRunning, runAction };
};
