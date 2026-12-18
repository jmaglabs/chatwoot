// Only web addresses become links (no javascript: or other schemes).
export const isHttpLink = value => {
  try {
    return ['http:', 'https:'].includes(new URL(value).protocol);
  } catch {
    return false;
  }
};

// WhatsApp writes bold as *text*; Markdown would show it as italic.
export const whatsappBold = text =>
  text?.replace(
    /(^|[^*\w])\*([^*\s](?:[^*\n]*[^*\s])?)\*(?![*\w])/g,
    '$1**$2**'
  );
