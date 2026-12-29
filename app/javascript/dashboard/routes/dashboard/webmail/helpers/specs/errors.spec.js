import { blobErrorMessage, serverErrorMessage } from '../errors';

describe('serverErrorMessage', () => {
  it('uses the translated validation error of the API', () => {
    const error = {
      response: { status: 422, data: { error: 'Informe um destinatário.' } },
    };

    expect(serverErrorMessage(error, 'Falhou')).toBe(
      'Informe um destinatário.'
    );
  });

  it('uses the reason of a refused record', () => {
    const error = {
      response: { status: 422, data: { message: 'Contato na blacklist.' } },
    };

    expect(serverErrorMessage(error, 'Falhou')).toBe('Contato na blacklist.');
  });

  it('falls back when the validation error is empty', () => {
    const error = { response: { status: 422, data: { error: '  ' } } };

    expect(serverErrorMessage(error, 'Falhou')).toBe('Falhou');
  });

  it('never shows technical texts of other failures', () => {
    [401, 404, 500].forEach(status => {
      const error = { response: { status, data: { error: 'Not Found' } } };
      expect(serverErrorMessage(error, 'Falhou')).toBe('Falhou');
    });
    expect(serverErrorMessage(new Error('Network Error'), 'Falhou')).toBe(
      'Falhou'
    );
    expect(serverErrorMessage(undefined)).toBe('');
  });
});

describe('blobErrorMessage', () => {
  // The Blob of jsdom has no `text`.
  const failure = (status, text) => ({
    response: {
      status,
      data: Object.assign(new Blob([text]), { text: async () => text }),
    },
  });

  it('reads the translated error out of a failed download', async () => {
    const error = failure(422, '{"error":"A pasta não existe mais."}');

    expect(await blobErrorMessage(error, 'Falhou')).toBe(
      'A pasta não existe mais.'
    );
  });

  it('falls back when there is no text for the person', async () => {
    expect(await blobErrorMessage(failure(422, '<html>'), 'Falhou')).toBe(
      'Falhou'
    );
    expect(
      await blobErrorMessage(failure(500, '{"error":"x"}'), 'Falhou')
    ).toBe('Falhou');
    expect(await blobErrorMessage(new Error('offline'), 'Falhou')).toBe(
      'Falhou'
    );
  });
});
