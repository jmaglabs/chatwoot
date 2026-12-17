import { useAlert } from 'dashboard/composables';

// WhatsApp Manager page that lists the Flows of the WhatsApp Business Account.
export const flowBuilderUrl = businessAccountId => {
  const base = 'https://business.facebook.com/wa/manage/flows/';
  return businessAccountId
    ? `${base}?waba_id=${encodeURIComponent(businessAccountId)}`
    : base;
};

// Settings › Inboxes › <inbox> › Configuration, where a new access token is
// pasted. The account id comes from the current route (Vue Router keeps the
// required params the target does not set).
export const inboxConfigurationRoute = inboxId => ({
  name: 'settings_inbox_show',
  params: { inboxId, tab: 'configuration' },
});

// Inbox whose access token Meta refused, or null for any other error.
export const tokenInboxId = error => {
  const data = error?.response?.data || {};
  return data.error_kind === 'token' && data.inbox_id ? data.inbox_id : null;
};

// Alert with the API text (already in the user's language), else the fallback.
// When Meta refused the inbox access token, the alert links to the inbox
// Configuration so the user can paste a new token.
export const alertFlowError = (error, fallback, linkLabel) => {
  const message = error?.response?.data?.error || fallback;
  const inboxId = tokenInboxId(error);
  if (inboxId) {
    useAlert(message, {
      type: 'link',
      to: inboxConfigurationRoute(inboxId),
      message: linkLabel,
      duration: 10000,
    });
    return;
  }
  useAlert(message);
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

// Categories Meta accepts when creating a Flow.
export const FLOW_CATEGORIES = [
  'SIGN_UP',
  'SIGN_IN',
  'APPOINTMENT_BOOKING',
  'LEAD_GENERATION',
  'CONTACT_US',
  'CUSTOMER_SUPPORT',
  'SURVEY',
  'OTHER',
];

export const DEPRECATABLE_STATUSES = ['PUBLISHED', 'THROTTLED', 'BLOCKED'];

// Line and column of an offset in the text (both start at 1).
export const positionToLineColumn = (text, position) => {
  const before = text.slice(0, Math.max(0, position));
  const lines = before.split('\n');
  return { line: lines.length, column: lines[lines.length - 1].length + 1 };
};

// Checks the JSON in the browser before it goes to Meta. Returns null when it
// parses, or { line, column } of the problem (null when the browser does not
// say where).
export const localJsonError = text => {
  try {
    JSON.parse(text);
    return null;
  } catch (error) {
    const message = String(error?.message || '');
    const lineColumn = message.match(/line (\d+) column (\d+)/i);
    if (lineColumn) {
      return { line: Number(lineColumn[1]), column: Number(lineColumn[2]) };
    }
    const position = message.match(/position (\d+)/i);
    if (position) return positionToLineColumn(text, Number(position[1]));
    return { line: null, column: null };
  }
};

// Where a Meta validation error is: its own lines/columns, else the first
// pointer. Returns null when Meta did not say.
export const errorLocation = error => {
  const source =
    error?.line_start != null ? error : (error?.pointers || [])[0] || {};
  if (source.line_start == null) return null;
  return {
    line: source.line_start,
    column: source.column_start ?? null,
    lineEnd: source.line_end ?? source.line_start,
  };
};

export const errorPaths = error =>
  (error?.pointers || []).map(pointer => pointer.path).filter(Boolean);

// Only Meta preview links go into the iframe.
export const safePreviewUrl = url => {
  try {
    const parsed = new URL(url);
    const isMeta =
      parsed.hostname === 'facebook.com' ||
      parsed.hostname.endsWith('.facebook.com');
    return parsed.protocol === 'https:' && isMeta ? parsed.toString() : null;
  } catch {
    return null;
  }
};
