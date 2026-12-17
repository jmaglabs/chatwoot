// Same limits the server checks (Whatsapp::Flows::SendService).
export const FLOW_LIMITS = {
  header: 60,
  body: 1024,
  footer: 60,
  cta: 30,
  dataKeys: 50,
};

const length = value => (value || '').trim().length;

// Returns { field: 'required' | 'too_long' | 'invalid' } for what blocks the send.
export const flowFormErrors = form => {
  const errors = {};
  if (!form.whatsappFlowId) errors.whatsappFlowId = 'required';
  if (!length(form.screen)) errors.screen = 'required';
  if (!length(form.body)) errors.body = 'required';
  if (!length(form.cta)) errors.cta = 'required';
  ['header', 'body', 'footer', 'cta'].forEach(field => {
    if (length(form[field]) > FLOW_LIMITS[field]) errors[field] = 'too_long';
  });

  const keys = (form.data || [])
    .filter(row => length(row.key) || length(row.value))
    .map(row => row.key.trim());
  const hasBlankKey = keys.some(key => !key);
  const hasDuplicate = new Set(keys).size !== keys.length;
  if (hasBlankKey || hasDuplicate || keys.length > FLOW_LIMITS.dataKeys) {
    errors.data = 'invalid';
  }
  return errors;
};

// Body for POST /conversations/:id/whatsapp_flows. Empty optional texts and
// empty data rows are left out.
export const buildSendPayload = form => {
  const payload = {
    whatsapp_flow_id: form.whatsappFlowId,
    screen: form.screen.trim(),
    body: form.body.trim(),
    cta: form.cta.trim(),
  };
  ['header', 'footer'].forEach(field => {
    const value = (form[field] || '').trim();
    if (value) payload[field] = value;
  });
  const data = (form.data || []).reduce((result, row) => {
    const key = (row.key || '').trim();
    if (key) result[key] = (row.value || '').trim();
    return result;
  }, {});
  if (Object.keys(data).length) payload.data = data;
  return payload;
};

// Templates whose buttons include a Flow button (sent outside the 24-hour window).
export const hasFlowButton = buttonsComponent =>
  (buttonsComponent?.buttons || []).some(
    button => button.type?.toUpperCase() === 'FLOW'
  );
