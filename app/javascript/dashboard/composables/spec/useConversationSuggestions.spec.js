import { ref } from 'vue';
import { flushPromises } from '@vue/test-utils';
import ConversationAPI from 'dashboard/api/conversations';
import { useConversationSuggestions } from '../useConversationSuggestions';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ isCloudFeatureEnabled: () => true }),
}));
vi.mock('dashboard/api/conversations', () => ({
  default: { getSuggestions: vi.fn() },
}));

const conversation = ref({
  id: 5,
  messages: [{ id: 1, message_type: 0, private: false }],
});

describe('useConversationSuggestions errors', () => {
  beforeEach(() => vi.clearAllMocks());

  it('says where to set the key when the account has none', async () => {
    ConversationAPI.getSuggestions.mockRejectedValue({
      response: {
        data: {
          error_code: 'api_key_missing',
          error:
            'Configure a sua API key em Configurações › Inteligência artificial.',
        },
      },
    });
    const { toggleSuggestions, isActive } = useConversationSuggestions(
      'labels',
      conversation
    );

    await toggleSuggestions();
    await flushPromises();

    expect(alert).toHaveBeenCalledWith(
      'Configure a sua API key em Configurações › Inteligência artificial.'
    );
    expect(isActive.value).toBe(false);
  });

  it('repeats what the server says when AI is off or over the limit', async () => {
    ConversationAPI.getSuggestions.mockRejectedValue({
      response: {
        data: { error_code: 'over_budget', error: 'Limite mensal atingido.' },
      },
    });
    const { toggleSuggestions } = useConversationSuggestions(
      'labels',
      conversation
    );

    await toggleSuggestions();
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Limite mensal atingido.');
  });

  it('keeps the generic message for other failures', async () => {
    ConversationAPI.getSuggestions.mockRejectedValue({
      response: { data: { error: 'boom' } },
    });
    const { toggleSuggestions } = useConversationSuggestions(
      'priority',
      conversation
    );

    await toggleSuggestions();
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('CONVERSATION.SUGGESTIONS.ERROR');
  });
});
