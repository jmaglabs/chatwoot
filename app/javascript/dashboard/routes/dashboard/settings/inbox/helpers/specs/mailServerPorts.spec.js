import {
  imapPortForSsl,
  imapPortWarning,
  smtpPortForEncryption,
  smtpPortWarning,
} from '../mailServerPorts';

describe('#smtpPortWarning', () => {
  it('warns when port 465 is used with STARTTLS', () => {
    expect(smtpPortWarning(465, { ssl: false, starttls: true })).toBe(
      'PORT_465_WITH_STARTTLS'
    );
  });

  it('warns when port 587 is used with SSL/TLS', () => {
    expect(smtpPortWarning('587', { ssl: true, starttls: false })).toBe(
      'PORT_587_WITH_SSL'
    );
  });

  it('accepts the usual combinations and unusual ports', () => {
    expect(smtpPortWarning(465, { ssl: true, starttls: false })).toBeNull();
    expect(smtpPortWarning(587, { ssl: false, starttls: true })).toBeNull();
    expect(smtpPortWarning(2525, { ssl: false, starttls: true })).toBeNull();
    expect(smtpPortWarning('', { ssl: true, starttls: false })).toBeNull();
  });
});

describe('#smtpPortForEncryption', () => {
  it('moves between the usual ports when the encryption changes', () => {
    expect(smtpPortForEncryption(587, 'ssl')).toBe(465);
    expect(smtpPortForEncryption(465, 'starttls')).toBe(587);
  });

  it('fills an empty port', () => {
    expect(smtpPortForEncryption('', 'ssl')).toBe(465);
    expect(smtpPortForEncryption(null, 'starttls')).toBe(587);
  });

  it('keeps a port chosen by the user', () => {
    expect(smtpPortForEncryption(2525, 'ssl')).toBe(2525);
  });
});

describe('#imapPortWarning', () => {
  it('warns when the port does not fit the SSL option', () => {
    expect(imapPortWarning(143, true)).toBe('PORT_143_WITH_SSL');
    expect(imapPortWarning('993', false)).toBe('PORT_993_WITHOUT_SSL');
  });

  it('accepts the usual combinations', () => {
    expect(imapPortWarning(993, true)).toBeNull();
    expect(imapPortWarning(143, false)).toBeNull();
    expect(imapPortWarning(1143, true)).toBeNull();
  });
});

describe('#imapPortForSsl', () => {
  it('moves between the usual ports when SSL changes', () => {
    expect(imapPortForSsl(143, true)).toBe(993);
    expect(imapPortForSsl(993, false)).toBe(143);
    expect(imapPortForSsl('', true)).toBe(993);
  });

  it('keeps a port chosen by the user', () => {
    expect(imapPortForSsl(1143, false)).toBe(1143);
  });
});
