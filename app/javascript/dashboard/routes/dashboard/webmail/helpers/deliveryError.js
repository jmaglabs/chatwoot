// Turns the raw delivery error saved on a failed email message
// (content_attributes.external_error, written by Email::SendOnEmailService)
// into a reason key the mailbox can explain in plain words.

export const DELIVERY_ERROR_REASONS = {
  NOT_CONFIGURED: 'NOT_CONFIGURED',
  TIMEOUT: 'TIMEOUT',
  AUTHENTICATION: 'AUTHENTICATION',
  ENCRYPTION: 'ENCRYPTION',
  CONNECTION: 'CONNECTION',
  RECIPIENT: 'RECIPIENT',
  REJECTED: 'REJECTED',
  UNKNOWN: 'UNKNOWN',
};

// Checked in order: the first rule that matches wins. Encryption comes
// before authentication because servers answer "530 Must issue a STARTTLS
// command first" when the encryption setting is wrong.
const RULES = [
  [
    DELIVERY_ERROR_REASONS.NOT_CONFIGURED,
    /smtp is not configured|undefined method [`'"]?message_id[`'"]? for nil/i,
  ],
  [
    DELIVERY_ERROR_REASONS.TIMEOUT,
    /timeout|timed out|execution expired|readtimeout|opentimeout/i,
  ],
  [
    DELIVERY_ERROR_REASONS.ENCRYPTION,
    /\bssl\b|\btls\b|starttls|certificate|wrong version number|handshake/i,
  ],
  [
    DELIVERY_ERROR_REASONS.AUTHENTICATION,
    /authenticat|\b53[0-58]\b|5\.7\.[0-9]+ .*(auth|credential|password)|username and password|invalid credentials|login fail/i,
  ],
  [
    DELIVERY_ERROR_REASONS.CONNECTION,
    /connection refused|econnrefused|getaddrinfo|name or service not known|not a public address|unreachable|connection reset|econnreset|broken pipe|socketerror|no route to host/i,
  ],
  [
    DELIVERY_ERROR_REASONS.RECIPIENT,
    /\b55[03]\b|5\.1\.[0-9]|user unknown|no such user|mailbox unavailable|recipient (address )?rejected|does not exist|invalid recipient/i,
  ],
  [
    DELIVERY_ERROR_REASONS.REJECTED,
    /\b5\d\d\b|smtpfatalerror|smtpsyntaxerror|refused the message/i,
  ],
];

export const deliveryErrorOf = message =>
  String(message?.content_attributes?.external_error || '').trim();

export const deliveryErrorReason = error => {
  const text = String(error || '');
  if (!text) return DELIVERY_ERROR_REASONS.UNKNOWN;
  const rule = RULES.find(([, pattern]) => pattern.test(text));
  return rule ? rule[0] : DELIVERY_ERROR_REASONS.UNKNOWN;
};
