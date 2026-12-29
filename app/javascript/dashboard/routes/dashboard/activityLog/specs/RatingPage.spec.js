import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import RatingPage from '../RatingPage.vue';

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => ({ params: { reviewId: '55' }, query: {} }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiAudit', () => ({ default: { review: vi.fn() } }));
vi.mock('../../crm/components/CrmPageLayout.vue', () => ({
  default: {
    name: 'CrmPageLayout',
    props: ['title', 'backUrl', 'backLabel'],
    template: '<div><h1>{{ title }}</h1><slot /></div>',
  },
}));

const rating = (attributes = {}) => ({
  id: 55,
  channel: 'call',
  date: '2026-12-28',
  status: 'rated',
  score: 8.9,
  handled_by: 'human',
  agent_name: 'Ana Exemplo',
  summary: 'Atendimento cordial.',
  improvement: 'Confirmar o pedido.',
  excerpt: null,
  criteria: [
    { id: 1, name: 'Cordialidade', scale: 'score', weight: 2, score: 9 },
    { id: 2, name: 'Deu bom dia', scale: 'yes_no', weight: 1, score: 0 },
  ],
  call_data: { direction: 'inbound', duration_seconds: 65, missed: false },
  call: { key: 'whatsapp-7', display_id: 44 },
  contact_name: 'Cliente Exemplo',
  inbox_name: 'Loja',
  conversation_id: 12,
  marked: false,
  rated_at: '2026-12-29T02:50:00Z',
  ...attributes,
});

const mountPage = async (role = 'administrator') => {
  const wrapper = mount(RatingPage, {
    global: {
      plugins: [createStore({ getters: { getCurrentRole: () => role } })],
      stubs: { RouterLink: RouterLinkStub, Spinner: true },
    },
  });
  await flushPromises();
  return wrapper;
};
const has = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
const linkOf = (wrapper, id) =>
  wrapper
    .findAllComponents(RouterLinkStub)
    .find(link => link.attributes('data-testid') === id)
    .props('to');

describe('page of one rating', () => {
  it('shows the score of a call, why, and the way to the call', async () => {
    CrmAiAuditAPI.review.mockResolvedValue({ data: rating() });
    const wrapper = await mountPage();
    expect(CrmAiAuditAPI.review).toHaveBeenCalledWith('55');
    expect(wrapper.get('h1').text()).toBe('Avaliação da ligação #44');
    expect(wrapper.text()).toContain('8,9');
    expect(wrapper.text()).toContain('Atendimento cordial.');
    expect(wrapper.text()).toContain('Confirmar o pedido.');
    const criteria = wrapper.findAll('[data-testid="rating-criterion"]');
    expect(criteria[0].text()).toContain('9');
    expect(criteria[1].text()).toContain('Não');
    expect(linkOf(wrapper, 'rating-call')).toMatchObject({
      name: 'call_log',
      query: { search: '#44' },
    });
    expect(linkOf(wrapper, 'rating-conversation')).toMatchObject({
      params: { conversation_id: 12 },
    });
  });

  it.each([
    ['no_transcript', null, 'não tem transcrição nem gravação'],
    ['no_transcript', 'audio_too_long', 'longa demais'],
    ['error', null, 'A avaliação falhou'],
    ['no_customer', null, 'O cliente não escreveu'],
  ])('says why there is no score: %s %s', async (status, reason, text) => {
    CrmAiAuditAPI.review.mockResolvedValue({
      data: rating({
        status,
        score: null,
        criteria: [],
        summary: null,
        improvement: null,
        call_data: { missed: false, reason },
      }),
    });
    const wrapper = await mountPage();
    expect(wrapper.get('[data-testid="rating-why"]').text()).toContain(text);
    expect(wrapper.text()).not.toContain('Avaliado em');
  });

  it('opens nothing when what was rated is gone', async () => {
    CrmAiAuditAPI.review.mockResolvedValue({
      data: rating({ call: null, conversation_id: null, call_data: null }),
    });
    const wrapper = await mountPage();
    expect(wrapper.get('h1').text()).toBe('Avaliação de uma ligação');
    expect(has(wrapper, 'rating-call')).toBe(false);
    expect(has(wrapper, 'rating-conversation')).toBe(false);
  });

  it('takes an attendant back to their own summary', async () => {
    CrmAiAuditAPI.review.mockResolvedValue({ data: rating() });
    const back = wrapper =>
      wrapper.getComponent({ name: 'CrmPageLayout' }).props('backUrl');
    expect(back(await mountPage())).toMatchObject({
      name: 'activity_log',
      query: { tipo: 'avaliacoes' },
    });
    expect(back(await mountPage('agent')).name).toBe('crm_ai_activity');
  });

  it('tells a missing rating from one that did not load', async () => {
    CrmAiAuditAPI.review.mockRejectedValueOnce({ response: { status: 404 } });
    const missing = await mountPage();
    expect(missing.text()).toContain('não existe ou você não pode vê-la');
    expect(missing.find('button').exists()).toBe(false);

    CrmAiAuditAPI.review.mockRejectedValueOnce(new Error('x'));
    const failed = await mountPage();
    CrmAiAuditAPI.review.mockResolvedValue({ data: rating() });
    await failed.get('button').trigger('click');
    await flushPromises();
    expect(has(failed, 'rating-score')).toBe(true);
  });
});
