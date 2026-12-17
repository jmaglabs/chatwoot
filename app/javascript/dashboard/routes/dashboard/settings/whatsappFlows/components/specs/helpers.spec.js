import { useAlert } from 'dashboard/composables';
import {
  DONT_COPY,
  alertFlowError,
  errorLocation,
  errorPaths,
  flowBuilderUrl,
  inboxConfigurationRoute,
  localJsonError,
  mappingFormFromFlow,
  mappingPayload,
  positionToLineColumn,
  safePreviewUrl,
  tokenInboxId,
} from '../helpers';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

describe('WhatsApp Flows settings helpers', () => {
  it('links to the Flows of the WhatsApp Business Account', () => {
    expect(flowBuilderUrl('123')).toBe(
      'https://business.facebook.com/wa/manage/flows/?waba_id=123'
    );
    expect(flowBuilderUrl('')).toBe(
      'https://business.facebook.com/wa/manage/flows/'
    );
  });

  it('starts every Flow field without a choice unless one was saved', () => {
    expect(
      mappingFormFromFlow({
        field_labels: { full_name: 'Nome', email: 'E-mail' },
        field_options: { plan: { '1_pro': 'Pro' } },
        contact_mapping: { email: 'email' },
      })
    ).toEqual({ full_name: '', email: 'email', plan: '' });
  });

  it('saves only the fields with a real target', () => {
    expect(
      mappingPayload({
        full_name: 'name',
        email: DONT_COPY,
        plan: '',
        city: 'custom_attribute:cidade',
      })
    ).toEqual({ full_name: 'name', city: 'custom_attribute:cidade' });
  });

  it('turns a text offset into line and column', () => {
    expect(positionToLineColumn('{\n  "a": 1,\n  x', 14)).toEqual({
      line: 3,
      column: 3,
    });
  });

  it('finds where the JSON is broken before sending it', () => {
    expect(localJsonError('{"version": "7.3"}')).toBeNull();
    const problem = localJsonError('{\n  "version": "7.3",\n  screens\n}');
    expect(problem.line).toBe(3);
    expect(problem.column).toBeGreaterThan(0);
  });

  it('reads the place of a Meta error from the error or its pointer', () => {
    expect(
      errorLocation({ line_start: 5, line_end: 6, column_start: 9 })
    ).toEqual({ line: 5, column: 9, lineEnd: 6 });
    expect(
      errorLocation({
        message: 'x',
        pointers: [{ line_start: 2, column_start: 4, path: 'screens[0]' }],
      })
    ).toEqual({ line: 2, column: 4, lineEnd: 2 });
    expect(errorLocation({ message: 'x' })).toBeNull();
    expect(
      errorPaths({ pointers: [{ path: 'screens[0].id' }, { line_start: 1 }] })
    ).toEqual(['screens[0].id']);
  });

  it('only accepts Meta preview links for the iframe', () => {
    expect(
      safePreviewUrl(
        'https://business.facebook.com/wa/manage/flows/1/preview/?token=x'
      )
    ).toContain('business.facebook.com');
    // eslint-disable-next-line no-script-url
    expect(safePreviewUrl('javascript:alert(1)')).toBeNull();
    expect(safePreviewUrl('https://evil.example/facebook.com')).toBeNull();
    expect(safePreviewUrl('http://business.facebook.com/x')).toBeNull();
    expect(safePreviewUrl(undefined)).toBeNull();
  });
});

describe('tokenInboxId', () => {
  it('returns the inbox only when Meta refused its token', () => {
    const data = { error: 'x', error_kind: 'token', inbox_id: 6 };
    expect(tokenInboxId({ response: { data } })).toBe(6);
    expect(
      tokenInboxId({ response: { data: { ...data, error_kind: 'rate' } } })
    ).toBeNull();
    expect(
      tokenInboxId({ response: { data: { ...data, inbox_id: null } } })
    ).toBeNull();
    expect(tokenInboxId(null)).toBeNull();
  });
});

describe('alertFlowError', () => {
  beforeEach(() => vi.clearAllMocks());

  it('links a refused token to the inbox Configuration', () => {
    alertFlowError(
      {
        response: {
          data: { error: 'Conexão expirou', error_kind: 'token', inbox_id: 6 },
        },
      },
      'Falhou',
      'Abrir Configuração da caixa'
    );

    expect(useAlert).toHaveBeenCalledWith('Conexão expirou', {
      type: 'link',
      to: inboxConfigurationRoute(6),
      message: 'Abrir Configuração da caixa',
      duration: 10000,
    });
    expect(inboxConfigurationRoute(6)).toEqual({
      name: 'settings_inbox_show',
      params: { inboxId: 6, tab: 'configuration' },
    });
  });

  it('shows other errors, or the fallback, without a link', () => {
    alertFlowError({ response: { data: { error: 'Limite' } } }, 'Falhou', 'x');
    alertFlowError(null, 'Falhou', 'x');

    expect(useAlert.mock.calls).toEqual([['Limite'], ['Falhou']]);
  });
});
