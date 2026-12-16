import {
  DELIVERY_ERROR_REASONS as REASONS,
  deliveryErrorOf,
  deliveryErrorReason,
} from '../deliveryError';

describe('deliveryErrorOf', () => {
  it('reads the error saved on the message', () => {
    expect(
      deliveryErrorOf({ content_attributes: { external_error: ' boom ' } })
    ).toBe('boom');
  });

  it('is empty when nothing was saved', () => {
    expect(deliveryErrorOf({})).toBe('');
    expect(deliveryErrorOf(null)).toBe('');
  });
});

describe('deliveryErrorReason', () => {
  it.each([
    ['SMTP is not configured for this inbox.', REASONS.NOT_CONFIGURED],
    [
      "NoMethodError: undefined method `message_id' for nil",
      REASONS.NOT_CONFIGURED,
    ],
    ['Net::OpenTimeout: execution expired', REASONS.TIMEOUT],
    ['Net::ReadTimeout with #<TCPSocket:(closed)>', REASONS.TIMEOUT],
    [
      'OpenSSL::SSL::SSLError: SSL_connect returned=1 errno=0 state=error: wrong version number',
      REASONS.ENCRYPTION,
    ],
    [
      'Net::SMTPAuthenticationError: 530 5.7.0 Must issue a STARTTLS command first',
      REASONS.ENCRYPTION,
    ],
    [
      'Net::SMTPAuthenticationError: 535 5.7.8 Username and Password not accepted',
      REASONS.AUTHENTICATION,
    ],
    [
      'Errno::ECONNREFUSED: Connection refused - connect(2) for "smtp.example.com" port 25',
      REASONS.CONNECTION,
    ],
    ['SocketError: getaddrinfo: Name or service not known', REASONS.CONNECTION],
    [
      'SafeMailServer::DisallowedAddressError: 10.0.0.5 is not a public address',
      REASONS.CONNECTION,
    ],
    [
      'Net::SMTPFatalError: 550 5.1.1 <x@example.com>: Recipient address rejected: User unknown',
      REASONS.RECIPIENT,
    ],
    [
      'Net::SMTPFatalError: 554 5.7.1 Message rejected as spam',
      REASONS.REJECTED,
    ],
    [
      'The SMTP server refused the message (see the server logs).',
      REASONS.REJECTED,
    ],
    ['Something odd happened', REASONS.UNKNOWN],
    ['', REASONS.UNKNOWN],
    [undefined, REASONS.UNKNOWN],
  ])('classifies %s', (error, reason) => {
    expect(deliveryErrorReason(error)).toBe(reason);
  });
});
