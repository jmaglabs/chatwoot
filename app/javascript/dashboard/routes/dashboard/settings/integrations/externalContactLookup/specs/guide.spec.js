import {
  NODE_SAMPLE,
  PHP_SAMPLE,
  TOKEN_PLACEHOLDER,
  buildAiPrompt,
  curlSample,
} from '../guide';

describe('external contact lookup guide', () => {
  const endpointUrl = 'https://crm.example.com/api/chatwoot/lookup';

  it('builds a curl sample with the saved URL and a token placeholder', () => {
    const sample = curlSample(endpointUrl);

    expect(sample).toContain(endpointUrl);
    expect(sample).toContain(TOKEN_PLACEHOLDER);
  });

  it('compares the token in constant time in the code samples', () => {
    expect(NODE_SAMPLE).toContain('timingSafeEqual');
    expect(PHP_SAMPLE).toContain('hash_equals');
  });

  it.each(['pt_BR', 'en'])(
    'builds AI instructions in %s without the real token',
    locale => {
      const prompt = buildAiPrompt({ locale, endpointUrl });

      expect(prompt).toContain(endpointUrl);
      expect(prompt).toContain('Bearer <token>');
      expect(prompt).toContain('"found"');
      // A real token is a long random string; the prompt only has placeholders.
      expect(prompt).not.toMatch(/[A-Za-z0-9]{24,}/);
    }
  );
});
