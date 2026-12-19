import {
  buildUrl,
  curlSample,
  javascriptSample,
  sendRequest,
} from '../request';

const base = 'https://exemplo.com.br/';
const operation = {
  method: 'post',
  path: '/contas/{id}/notas',
  access: ['USER'],
  parameters: [
    { name: 'id', in: 'path', schema: { type: 'integer', example: 42 } },
    { name: 'status[]', in: 'query', schema: { type: 'string' } },
  ],
  body: { type: 'application/json', example: { texto: "d'água" } },
  responses: [{ code: '200', content: { isFile: false } }],
};

describe('request', () => {
  it('builds the address, with the values escaped', () => {
    expect(buildUrl(operation, base, { id: '4/2', 'status[]': 'a b' })).toBe(
      'https://exemplo.com.br/contas/4%2F2/notas?status%5B%5D=a%20b'
    );
    expect(buildUrl(operation, base, {})).toBe(
      'https://exemplo.com.br/contas/{id}/notas'
    );
  });

  it('writes samples that can be pasted, without a real token', () => {
    expect(curlSample(operation, base)).toBe(
      [
        "curl 'https://exemplo.com.br/contas/42/notas' \\",
        '  -X POST \\',
        "  -H 'Authorization: Bearer SEU_TOKEN' \\",
        "  -H 'Content-Type: application/json' \\",
        `  -d '{\n  "texto": "d'\\''água"\n}'`,
      ].join('\n')
    );
    expect(javascriptSample(operation, base)).toContain(
      "Authorization: 'Bearer SEU_TOKEN'"
    );
  });

  describe('sendRequest', () => {
    beforeEach(() => {
      vi.stubGlobal(
        'fetch',
        vi.fn().mockResolvedValue(
          new Response('{"id":1}', {
            status: 201,
            headers: { 'content-type': 'application/json' },
          })
        )
      );
    });
    afterEach(() => vi.unstubAllGlobals());

    it('sends the token only in its header, without cookies', async () => {
      const result = await sendRequest({
        operation,
        base,
        values: { id: 42 },
        token: 'segredo',
        body: '{"texto":"oi"}',
      });

      const [url, options] = fetch.mock.calls[0];
      expect(url).not.toContain('segredo');
      expect(options).toMatchObject({
        method: 'POST',
        credentials: 'omit',
        referrerPolicy: 'no-referrer',
        body: '{"texto":"oi"}',
      });
      expect(options.headers.Authorization).toBe('Bearer segredo');
      expect(result).toMatchObject({
        status: 201,
        ok: true,
        text: '{\n  "id": 1\n}',
      });
    });

    it('does not send the token to a route that does not need it', async () => {
      await sendRequest({
        operation: { ...operation, access: [] },
        base,
        values: { id: 42 },
        token: 'segredo',
      });

      expect(fetch.mock.calls[0][1].headers.Authorization).toBeUndefined();
    });
  });
});
