import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ContactAPI from 'dashboard/api/contacts';

/**
 * Changes the situation or the temperature of one lead. `reasonDialogRef` goes on a
 * LostReasonDialog, which asks why the lead was lost.
 */
export function useLeadEditor() {
  const { t } = useI18n();
  const reasonDialogRef = ref(null);
  const isSaving = ref(false);

  // Resolves with the saved mark, or null when it was not saved.
  const changeLead = async ({ id, name }, changes) => {
    const reason =
      changes.status === 'lost' ? await reasonDialogRef.value.ask(name) : {};
    if (!reason) return null;

    isSaving.value = true;
    try {
      const { data } = await ContactAPI.updateLead(id, {
        ...changes,
        ...reason,
      });
      useAlert(t('CRM_LEADS.CONTACT.SAVED'));
      return data;
    } catch (_) {
      useAlert(t('CRM_LEADS.CONTACT.ERROR'));
      return null;
    } finally {
      isSaving.value = false;
    }
  };

  return { reasonDialogRef, isSaving, changeLead };
}
