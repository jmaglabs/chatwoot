// Usual ports of the mail protocols, used to hint the user while configuring an email inbox.
export const SMTP_SSL_PORT = 465;
export const SMTP_STARTTLS_PORT = 587;
export const IMAP_SSL_PORT = 993;
export const IMAP_PLAIN_PORT = 143;

const toPort = port => Number.parseInt(port, 10);

// Returns the i18n key of a warning when the SMTP port does not fit the chosen encryption, or null.
export const smtpPortWarning = (port, { ssl, starttls }) => {
  const value = toPort(port);
  if (ssl && value === SMTP_STARTTLS_PORT) return 'PORT_587_WITH_SSL';
  if (starttls && value === SMTP_SSL_PORT) return 'PORT_465_WITH_STARTTLS';
  return null;
};

// Port to use after switching the SMTP encryption; keeps any port that is not one of the usual ones.
export const smtpPortForEncryption = (port, encryption) => {
  const value = toPort(port);
  const isUsualPort =
    !value || value === SMTP_SSL_PORT || value === SMTP_STARTTLS_PORT;
  if (!isUsualPort) return port;
  return encryption === 'ssl' ? SMTP_SSL_PORT : SMTP_STARTTLS_PORT;
};

// Returns the i18n key of a warning when the IMAP port does not fit the SSL option, or null.
export const imapPortWarning = (port, sslEnabled) => {
  const value = toPort(port);
  if (sslEnabled && value === IMAP_PLAIN_PORT) return 'PORT_143_WITH_SSL';
  if (!sslEnabled && value === IMAP_SSL_PORT) return 'PORT_993_WITHOUT_SSL';
  return null;
};

// Port to use after switching the IMAP SSL option; keeps any port that is not one of the usual ones.
export const imapPortForSsl = (port, sslEnabled) => {
  const value = toPort(port);
  const isUsualPort =
    !value || value === IMAP_SSL_PORT || value === IMAP_PLAIN_PORT;
  if (!isUsualPort) return port;
  return sslEnabled ? IMAP_SSL_PORT : IMAP_PLAIN_PORT;
};
