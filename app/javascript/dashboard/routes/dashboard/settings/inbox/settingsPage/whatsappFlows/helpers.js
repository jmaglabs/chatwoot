import { useAlert } from 'dashboard/composables';

// WhatsApp Manager page that lists the Flows of the WhatsApp Business Account.
export const flowBuilderUrl = businessAccountId => {
  const base = 'https://business.facebook.com/wa/manage/flows/';
  return businessAccountId
    ? `${base}?waba_id=${encodeURIComponent(businessAccountId)}`
    : base;
};

// Value saved in the contact mapping for each choice of the select.
export const CUSTOM_ATTRIBUTE_PREFIX = 'custom_attribute:';
export const DONT_COPY = '__dont_copy__';

// Select value for each Flow field: the saved target, or '' when nothing was
// chosen (the select then shows its placeholder, never a preselected choice).
export const mappingFormFromFlow = flow => {
  const saved = flow.contact_mapping || {};
  const fields = new Set([
    ...Object.keys(flow.field_labels || {}),
    ...Object.keys(flow.field_options || {}),
    ...Object.keys(saved),
  ]);
  return [...fields].reduce((form, field) => {
    form[field] = saved[field] || '';
    return form;
  }, {});
};

// What goes to the API: only fields with a real target.
export const mappingPayload = form =>
  Object.entries(form).reduce((payload, [field, target]) => {
    if (target && target !== DONT_COPY) payload[field] = target;
    return payload;
  }, {});

// Opens a blank tab right away (browsers block tabs opened after a request)
// and sends it to the preview link once Meta returns it.
export const openFlowPreview = async (fetchPreview, messages) => {
  const tab = window.open('', '_blank');
  try {
    const { data } = await fetchPreview();
    if (!data?.preview_url) {
      tab?.close();
      useAlert(messages.unavailable);
      return;
    }
    if (tab) {
      tab.opener = null;
      tab.location.href = data.preview_url;
    } else {
      window.open(data.preview_url, '_blank', 'noopener,noreferrer');
    }
  } catch (error) {
    tab?.close();
    useAlert(error?.response?.data?.error || messages.failed);
  }
};
