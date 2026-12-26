import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store.js';
import { useConversationRequiredAttributes } from 'dashboard/composables/useConversationRequiredAttributes';
import { useBulkActions } from '../chatlist/useBulkActions';

vi.mock('vuex');
vi.mock('dashboard/composables');
vi.mock('dashboard/composables/store.js');
vi.mock('dashboard/composables/useConversationRequiredAttributes');
vi.mock('vue-i18n', async importOriginal => {
  const { createI18n } = await importOriginal();
  const { default: ptBR } = await import(
    'dashboard/i18n/locale/pt_BR/bulkActions.json'
  );
  const i18n = createI18n({
    legacy: false,
    locale: 'pt_BR',
    messages: { pt_BR: ptBR },
  });
  return { useI18n: () => i18n.global };
});

const REFUSED = { duration: 8000 };
const dispatch = vi.fn();
const checkMissingAttributes = vi.fn();

const answer = outcome =>
  dispatch.mockImplementation(async action =>
    action === 'bulkActions/process' ? outcome : undefined
  );

describe('useBulkActions', () => {
  beforeEach(() => {
    dispatch.mockReset();
    useAlert.mockClear();
    checkMissingAttributes.mockReset().mockReturnValue({ hasMissing: false });
    useStore.mockReturnValue({
      dispatch,
      getters: { getConversationById: id => ({ custom_attributes: { id } }) },
    });
    useMapGetter.mockReturnValue({ value: [1, 2, 3] });
    useConversationRequiredAttributes.mockReturnValue({
      checkMissingAttributes,
    });
  });

  it('says how many changed when none was refused', async () => {
    answer({ updated: 3, refused: {} });
    await useBulkActions().onUpdateConversations('snoozed', null);
    expect(useAlert).toHaveBeenCalledWith(
      'Status de 3 conversas atualizado com sucesso.'
    );
  });

  it('says how many changed, how many were refused and why', async () => {
    answer({ updated: 1, refused: { take_before_snooze: 2 } });
    await useBulkActions().onUpdateConversations('snoozed', null);
    expect(useAlert).toHaveBeenCalledWith(
      '1 conversa mudou. 2 recusadas: estão pendentes. Assuma as conversas antes de adiar.',
      REFUSED
    );
  });

  it('never tells of success when all were refused', async () => {
    answer({ updated: 0, refused: { take_before_snooze: 1, no_access: 2 } });
    await useBulkActions().onUpdateConversations('snoozed', null);
    expect(useAlert.mock.calls).toEqual([
      [
        'Nenhuma conversa mudou. 1 recusada: está pendente. Assuma a conversa antes de adiar. 2 recusadas: você não tem acesso a estas conversas.',
        REFUSED,
      ],
    ]);
  });

  it('counts the ones without the required attributes to resolve', async () => {
    checkMissingAttributes.mockImplementation(({ id }) => ({
      hasMissing: id === 2,
    }));
    answer({ updated: 2, refused: {} });
    await useBulkActions().onUpdateConversations('resolved', null);
    expect(useAlert).toHaveBeenCalledWith(
      '2 conversas mudaram. 1 recusada: preencha os atributos obrigatórios antes de resolver.',
      REFUSED
    );
  });

  it('tells when the conversation of a colleague was not passed on', async () => {
    answer({ updated: 2, refused: { assigned_to_other: 1 } });
    await useBulkActions().onAssignAgent({ id: 9, name: 'Ana' });
    expect(useAlert.mock.calls[0][0]).toBe(
      '2 conversas mudaram. 1 recusada: está com outra pessoa. Só quem atende a conversa ou um administrador pode passá-la adiante.'
    );
  });
});
