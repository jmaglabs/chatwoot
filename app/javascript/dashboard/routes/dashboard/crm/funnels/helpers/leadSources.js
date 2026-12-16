// Inboxes where a lead can open a conversation without sending a message.
export const LEAD_SOURCE_INBOX_CHANNELS = [
  'Channel::Api',
  'Channel::WebWidget',
  'Channel::Email',
  'Channel::Whatsapp',
  'Channel::Sms',
  'Channel::TwilioSms',
];

export const LEAD_SOURCE_MAPPING_FIELDS = [
  'name',
  'email',
  'phone',
  'title',
  'value',
  'notes',
];

export const LEAD_SOURCE_MAX_LABELS = 20;

// accepted: green; accepted with a remark (e.g. no conversation): neutral;
// test: neutral; rejected: red.
export const eventTone = event => {
  if (event?.status === 'rejected') return 'failure';
  if (event?.status === 'accepted' && !event.error_code) return 'success';
  return 'neutral';
};

export const EVENT_TONE_CLASSES = {
  success: 'bg-n-teal-3 text-n-teal-11',
  neutral: 'bg-n-alpha-2 text-n-slate-11',
  failure: 'bg-n-ruby-3 text-n-ruby-11',
};

// Administrators can always receive cards; agents only when the funnel has no
// member list or they are on it (same rule as the server).
export const assignableAgents = (agents, funnel) => {
  if (!funnel) return [];
  const members = funnel.member_ids || [];
  return (agents || []).filter(
    agent =>
      agent.role === 'administrator' ||
      !members.length ||
      members.includes(agent.id)
  );
};

export const leadSourceInboxes = inboxes =>
  (inboxes || []).filter(inbox =>
    LEAD_SOURCE_INBOX_CHANNELS.includes(inbox.channel_type)
  );

const shellQuote = value => `'${String(value).replace(/'/g, `'\\''`)}'`;

export const curlExample = (url, sample) =>
  [
    `curl -X POST ${shellQuote(url)} \\`,
    `  -H 'Content-Type: application/json' \\`,
    `  -d ${shellQuote(JSON.stringify(sample))}`,
  ].join('\n');

const escapeHtml = value =>
  String(value)
    .replace(/&/g, '&amp;')
    .replace(/"/g, '&quot;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');

// Plain HTML form for any website. Field names follow the default keys, so it
// works without any mapping.
export const htmlFormExample = (url, labels) =>
  [
    `<form action="${escapeHtml(url)}" method="post">`,
    `  <input name="nome" placeholder="${escapeHtml(labels.name)}" required>`,
    `  <input name="email" type="email" placeholder="${escapeHtml(labels.email)}">`,
    `  <input name="telefone" type="tel" placeholder="${escapeHtml(labels.phone)}">`,
    `  <textarea name="mensagem" placeholder="${escapeHtml(labels.notes)}"></textarea>`,
    `  <button type="submit">${escapeHtml(labels.submit)}</button>`,
    '</form>',
  ].join('\n');
