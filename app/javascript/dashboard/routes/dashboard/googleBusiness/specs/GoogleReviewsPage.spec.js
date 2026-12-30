import { flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import GoogleReviewsPage from '../GoogleReviewsPage.vue';

withFullI18n('pt_BR');
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/api/googleBusinessReviews', () => ({
  default: {
    get: vi.fn(),
    sync: vi.fn(),
    reply: vi.fn(),
    editReply: vi.fn(),
    deleteReply: vi.fn(),
    approveSuggestion: vi.fn(),
    refuseSuggestion: vi.fn(),
    getBacklog: vi.fn(),
    startBacklog: vi.fn(),
    cancelBacklog: vi.fn(),
  },
}));
const alert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));
HTMLDialogElement.prototype.showModal = function showModal() {
  this.setAttribute('open', '');
};
HTMLDialogElement.prototype.close = function close() {
  this.removeAttribute('open');
};

// Fictitious people and businesses only; no call to Google.
const profile = (id, over = {}) => ({
  id,
  title: `Loja ${id}`,
  address: 'Rua Exemplo, 1',
  total_review_count: 12,
  average_rating: 4.46,
  synced_at: 1766000000,
  error: null,
  ...over,
});
const review = (id, over = {}) => ({
  id,
  rating: 2,
  comment: `Comentário ${id}`,
  reviewer_name: `Pessoa ${id}`,
  version: `v${id}`,
  profile_id: 1,
  profile_title: 'Loja 1',
  reviewed_at: 1766000000,
  updated_at: 1766000000,
  negative: true,
  awaiting_reply: true,
  reply: null,
  ...over,
});
const answered = (id, reply = {}, over = {}) =>
  review(id, {
    awaiting_reply: false,
    reply: {
      text: 'Obrigado pela visita!',
      state: 'approved',
      violation: null,
      at: 1766000500,
      user_name: 'Ana Exemplo',
      ...reply,
    },
    ...over,
  });
const suggested = (id, suggestion = {}, over = {}) =>
  review(id, {
    suggestion: {
      status: 'waiting',
      category: 'criticism',
      text: `Sugestão ${id}`,
      error_code: null,
      error: null,
      ...suggestion,
    },
    ...over,
  });
const answer = (
  payload,
  { next = null, profiles = [profile(1)], lost, ai } = {}
) => ({
  data: {
    payload,
    meta: { next_page: next, profiles, lost_profiles: lost, ai },
  },
});
const backlog = (estimate = {}, run = null) => ({
  data: {
    estimate: {
      count: 40,
      total_cents: 12,
      cap_cents: 15.6,
      remaining_cents: null,
      over_budget: false,
      problem: null,
      ...estimate,
    },
    run,
  },
});
const refusal = data => ({ response: { status: 422, data } });

let wrapper;
let router;
const mountPage = async ({
  query = {},
  admin = true,
  allowed = true,
  negative = 0,
} = {}) => {
  usePolicy.mockReturnValue({
    can: () => allowed,
    checkPermissions: () => admin,
  });
  const page = { template: '<div />' };
  router = createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId/google-business/reviews',
        name: 'google_business_reviews',
        component: page,
      },
      {
        path: '/app/accounts/:accountId/settings/google-business',
        name: 'google_business_settings',
        component: page,
      },
      {
        path: '/app/accounts/:accountId/settings/google-business/:profileId',
        name: 'google_business_profile',
        component: page,
      },
    ],
  });
  await router.push({
    name: 'google_business_reviews',
    params: { accountId: 1 },
    query,
  });
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getUISettings: () => ({}),
      'googleBusinessReviews/getNegativeAwaitingCount': () => negative,
    },
  });
  wrapper = mount(GoogleReviewsPage, {
    attachTo: document.body,
    global: { plugins: [router, store], directives: { tooltip: () => {} } },
  });
  await flushPromises();
};
const find = id => wrapper.find(`[data-testid="google-${id}"]`);
const all = id => wrapper.findAll(`[data-testid="google-${id}"]`);
const press = async id => {
  await find(id).trigger('click');
  await flushPromises();
};
const write = async text => {
  await wrapper.find('textarea').setValue(text);
  await find('review-form').trigger('submit');
  await flushPromises();
};
const lastFilters = () => {
  const { signal, ...params } = GoogleBusinessReviewsAPI.get.mock.lastCall[0];
  return params;
};

describe('Google reviews page', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    GoogleBusinessReviewsAPI.get.mockResolvedValue(answer([review(7)]));
    GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(backlog());
    localStorage.clear();
  });
  afterEach(() => wrapper.unmount());

  describe('the list', () => {
    it('shows the stars, who wrote, the text and what has no reply', async () => {
      await mountPage();

      expect(all('review')).toHaveLength(1);
      expect(find('review-stars').attributes('aria-label')).toBe(
        '2 de 5 estrelas'
      );
      expect(find('review').text()).toContain('Pessoa 7');
      expect(find('review').text()).toContain('Comentário 7');
      expect(find('review-awaiting').text()).toBe('Sem resposta');
      expect(find('reviews-score').text()).toBe(
        'Nota 4,5 no Google, com 12 avaliações'
      );
      expect(find('review-profile').exists()).toBe(false);
    });

    it('explains an anonymous review with only the rating', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([review(7, { reviewer_name: null, comment: null })])
      );
      await mountPage();

      expect(find('review-author').text()).toBe('Cliente anônimo');
      expect(find('review').text()).toContain('Deu só a nota');
    });

    it('says why Google rejected a reply', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([
          answered(
            7,
            { state: 'rejected', violation: 'Tem um telefone.' },
            { awaiting_reply: true }
          ),
        ])
      );
      await mountPage({ admin: false });

      expect(find('review-rejected').text()).toContain('Tem um telefone.');
      expect(find('review-open-reply').text()).toBe('Responder de novo');
      expect(find('review-open-delete').exists()).toBe(false);
    });

    it('brings the next page and keeps the ones already open', async () => {
      GoogleBusinessReviewsAPI.get.mockImplementation(({ page }) =>
        Promise.resolve(
          page === 1 ? answer([review(7)], { next: 2 }) : answer([review(6)])
        )
      );
      await mountPage();
      await press('reviews-more');

      expect(all('review')).toHaveLength(2);
      expect(find('reviews-more').exists()).toBe(false);
    });

    it('offers to try again after an error', async () => {
      GoogleBusinessReviewsAPI.get.mockRejectedValueOnce(new Error());
      await mountPage();
      expect(wrapper.text()).toContain('Não deu para carregar as avaliações.');

      await wrapper
        .findAll('button')
        .find(button => button.text() === 'Tentar de novo')
        .trigger('click');
      await flushPromises();
      expect(all('review')).toHaveLength(1);
    });

    it('sends an account without profiles to the connection, only the administrator', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([], { profiles: [] })
      );
      await mountPage({ admin: false });
      expect(find('reviews-no-profile').text()).toContain('um administrador');
      expect(find('reviews-no-profile').find('button').exists()).toBe(false);
      wrapper.unmount();

      await mountPage();
      await find('reviews-no-profile').find('button').trigger('click');
      await flushPromises();
      expect(router.currentRoute.value.name).toBe('google_business_settings');
    });

    it('says that the first reading is still going on', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([], { profiles: [profile(1, { synced_at: null })] })
      );
      await mountPage();

      expect(wrapper.text()).toContain('Buscando as avaliações no Google');
    });

    it('shows which profile Google did not let read, and why', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([review(7)], {
          profiles: [
            profile(1),
            profile(2, { error: 'Perfil não verificado.' }),
          ],
        })
      );
      await mountPage();

      expect(all('reviews-profile-error')).toHaveLength(1);
      expect(find('reviews-profile-error').text()).toContain('Loja 2');
      expect(find('review-profile').text()).toBe('Loja 1');
    });

    it('reads again when the server says that something changed', async () => {
      vi.useFakeTimers();
      await mountPage();
      emitter.emit(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, {});
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([review(8), review(7)])
      );
      await vi.advanceTimersByTimeAsync(1100);
      vi.useRealTimers();

      expect(all('review')).toHaveLength(2);
    });

    it('stays when the next page does not come', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValueOnce(
        answer([review(7)], { next: 2 })
      );
      await mountPage();
      GoogleBusinessReviewsAPI.get.mockRejectedValueOnce(new Error('offline'));
      await press('reviews-more');

      expect(all('review')).toHaveLength(1);
      expect(find('reviews-more').exists()).toBe(true);
      expect(alert).toHaveBeenCalledWith(
        'Não deu para carregar as avaliações.'
      );
    });
  });

  describe('the filters', () => {
    it('asks the server and lives in the address', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([review(7)], { profiles: [profile(1), profile(2)] })
      );
      await mountPage();
      const pick = async (name, value) => {
        await find(`reviews-filter-${name}`).find('select').setValue(value);
        await flushPromises();
      };
      await pick('profile', '2');
      await pick('rating', '5');
      await pick('status', 'replied');

      expect(lastFilters()).toEqual({
        profile_id: '2',
        rating: '5',
        status: 'replied',
        page: 1,
      });
      expect(router.currentRoute.value.query).toEqual({
        profile: '2',
        rating: '5',
        status: 'replied',
      });

      await press('reviews-clear');
      expect(lastFilters()).toEqual({ page: 1 });
    });

    it('ignores a filter it does not know', async () => {
      await mountPage({
        query: { rating: '9', status: 'x', profile: 'abc' },
      });

      expect(lastFilters()).toEqual({ page: 1 });
    });

    it('offers the negative ones without a reply, until they are on the screen', async () => {
      await mountPage({ negative: 2 });
      expect(find('reviews-negative').text()).toContain(
        '2 avaliações negativas sem resposta.'
      );
      await press('reviews-show-negative');

      expect(lastFilters()).toEqual({
        rating: 'negative',
        status: 'awaiting',
        page: 1,
      });
      expect(find('reviews-negative').exists()).toBe(false);
    });
  });

  describe('the reply', () => {
    it('sends the text once, with the review that was on the screen', async () => {
      let finish;
      GoogleBusinessReviewsAPI.reply.mockReturnValue(
        new Promise(resolve => {
          finish = resolve;
        })
      );
      await mountPage({ admin: false });
      await press('review-open-reply');
      await write('  Obrigado!  ');
      await find('review-form').trigger('submit');

      expect(GoogleBusinessReviewsAPI.reply.mock.calls).toEqual([
        [7, { text: 'Obrigado!', version: 'v7' }],
      ]);
      finish({ data: answered(7, { state: 'pending' }) });
      await flushPromises();

      expect(find('review-form').exists()).toBe(false);
      expect(find('review-reply').text()).toContain('Em análise no Google');
      expect(alert).toHaveBeenCalledWith('Resposta enviada ao Google.');
    });

    it('does not send an empty text or one over the limit of Google', async () => {
      await mountPage();
      await press('review-open-reply');
      await write('   ');
      // 4,100 bytes: each "é" takes two.
      await write('é'.repeat(2050));

      expect(find('review-limit').text()).toContain('Passou do limite');
      expect(GoogleBusinessReviewsAPI.reply).not.toHaveBeenCalled();
    });

    it('keeps the text and shows the review as it is now when it changed', async () => {
      GoogleBusinessReviewsAPI.reply.mockRejectedValueOnce(
        refusal({
          message: 'Esta avaliação mudou no Google.',
          code: 'review_changed',
          review: review(7, { comment: 'Texto novo', version: 'v8' }),
        })
      );
      await mountPage();
      await press('review-open-reply');
      await write('Obrigado!');

      expect(find('review-form-error').text()).toBe(
        'Esta avaliação mudou no Google.'
      );
      expect(find('review').text()).toContain('Texto novo');
      expect(wrapper.find('textarea').element.value).toBe('Obrigado!');

      GoogleBusinessReviewsAPI.reply.mockResolvedValueOnce({
        data: answered(7),
      });
      await write('Obrigado!');
      expect(GoogleBusinessReviewsAPI.reply).toHaveBeenLastCalledWith(7, {
        text: 'Obrigado!',
        version: 'v8',
      });
    });

    describe('while it is being written', () => {
      const serverChanges = async () => {
        vi.useFakeTimers();
        emitter.emit(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, {});
        await vi.advanceTimersByTimeAsync(1100);
        vi.useRealTimers();
        await flushPromises();
      };
      const startWriting = async () => {
        await mountPage({ query: { status: 'awaiting' } });
        await all('review-open-reply')[0].trigger('click');
        await wrapper.find('textarea').setValue('Meu rascunho');
      };

      it('survives a reading that fails', async () => {
        await startWriting();
        GoogleBusinessReviewsAPI.get.mockRejectedValue(new Error('offline'));
        await serverChanges();

        expect(wrapper.find('textarea').element.value).toBe('Meu rascunho');
      });

      it('survives the reply of somebody else, until the form closes', async () => {
        const older = review(6, { updated_at: 1765000000 });
        GoogleBusinessReviewsAPI.get.mockResolvedValue(
          answer([review(7), older])
        );
        await startWriting();
        GoogleBusinessReviewsAPI.get.mockResolvedValue(answer([older]));
        await serverChanges();

        expect(all('review')).toHaveLength(2);
        expect(all('review')[0].find('textarea').element.value).toBe(
          'Meu rascunho'
        );

        await press('review-cancel');
        await serverChanges();
        expect(all('review')).toHaveLength(1);
      });
    });

    it('is not undone by a list asked for before it was sent', async () => {
      await mountPage();
      // Like the browser: it only ends when the page gives up on it.
      let isPending = true;
      GoogleBusinessReviewsAPI.get.mockImplementationOnce(
        ({ signal }) =>
          new Promise((_, reject) => {
            signal.addEventListener('abort', () => {
              isPending = false;
              reject(new DOMException('', 'AbortError'));
            });
          })
      );
      vi.useFakeTimers();
      emitter.emit(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, {});
      await vi.advanceTimersByTimeAsync(1100);
      vi.useRealTimers();

      GoogleBusinessReviewsAPI.get.mockResolvedValue(answer([answered(7)]));
      GoogleBusinessReviewsAPI.reply.mockResolvedValue({ data: answered(7) });
      await press('review-open-reply');
      await write('Obrigado!');

      expect(isPending).toBe(false);
      expect(GoogleBusinessReviewsAPI.get).toHaveBeenCalledTimes(3);
      expect(find('review-reply').exists()).toBe(true);
    });

    it('takes out of the list a review that left Google', async () => {
      GoogleBusinessReviewsAPI.reply.mockRejectedValue(
        refusal({ message: 'Não existe mais.', review: null })
      );
      await mountPage();
      await press('review-open-reply');
      await write('Obrigado!');

      expect(all('review')).toHaveLength(0);
      expect(alert).toHaveBeenCalledWith('Não existe mais.');
    });

    it('asks to check first when nobody knows if it was sent', async () => {
      GoogleBusinessReviewsAPI.reply.mockRejectedValue(new Error('offline'));
      await mountPage();
      await press('review-open-reply');
      await write('Obrigado!');

      expect(find('review-form-error').text()).toContain(
        'confira antes de tentar de novo'
      );
      expect(all('review')).toHaveLength(1);
    });
  });

  describe('a reply that is already on Google', () => {
    const confirmDelete = () =>
      wrapper
        .findAllComponents({ name: 'Dialog' })
        .find(dialog => dialog.props('type') === 'alert')
        .vm.$emit('confirm');

    beforeEach(() => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(answer([answered(7)]));
    });

    it('is only for administrators to edit and delete', async () => {
      await mountPage({ admin: false });

      expect(find('review-reply').text()).toContain('por Ana Exemplo');
      ['open-reply', 'open-edit', 'open-delete'].forEach(action =>
        expect(find(`review-${action}`).exists()).toBe(false)
      );
      expect(find('reviews-sync').exists()).toBe(false);
    });

    it('is edited from its text', async () => {
      GoogleBusinessReviewsAPI.editReply.mockResolvedValue({
        data: answered(7, { text: 'Voltem sempre!' }),
      });
      await mountPage();
      await press('review-open-edit');
      expect(wrapper.find('textarea').element.value).toBe(
        'Obrigado pela visita!'
      );
      await write('Voltem sempre!');

      expect(GoogleBusinessReviewsAPI.editReply).toHaveBeenCalledWith(7, {
        text: 'Voltem sempre!',
        version: 'v7',
      });
      expect(find('review-reply').text()).toContain('Voltem sempre!');
    });

    it('shows the one written on Google meanwhile before it takes another', async () => {
      GoogleBusinessReviewsAPI.editReply.mockRejectedValueOnce(
        refusal({
          message: 'Esta avaliação mudou no Google.',
          code: 'review_changed',
          review: answered(
            7,
            { text: 'Escrita pelo dono', user_name: null },
            { version: 'v8' }
          ),
        })
      );
      await mountPage();
      await press('review-open-edit');
      expect(find('review-reply').exists()).toBe(false);
      await write('Voltem sempre!');

      expect(find('review-form-error').text()).toBe(
        'Esta avaliação mudou no Google.'
      );
      expect(find('review-reply').text()).toContain('Escrita pelo dono');
      expect(wrapper.find('textarea').element.value).toBe('Voltem sempre!');
      expect(GoogleBusinessReviewsAPI.editReply).toHaveBeenCalledTimes(1);
    });

    it('is deleted only after the confirmation', async () => {
      GoogleBusinessReviewsAPI.deleteReply.mockResolvedValue({
        data: review(7),
      });
      await mountPage();
      await press('review-open-delete');
      expect(GoogleBusinessReviewsAPI.deleteReply).not.toHaveBeenCalled();

      confirmDelete();
      await flushPromises();
      expect(GoogleBusinessReviewsAPI.deleteReply).toHaveBeenCalledWith(7, {
        version: 'v7',
      });
      expect(find('review-reply').exists()).toBe(false);
      expect(find('review-awaiting').exists()).toBe(true);
    });

    it('stays, with the reason, when Google refuses to delete it', async () => {
      GoogleBusinessReviewsAPI.deleteReply.mockRejectedValue(
        refusal({ message: 'O Google não respondeu.', review: answered(7) })
      );
      await mountPage();
      await press('review-open-delete');
      confirmDelete();
      await flushPromises();

      expect(alert).toHaveBeenCalledWith('O Google não respondeu.');
      expect(find('review-reply').exists()).toBe(true);
    });
  });

  describe('what the AI wrote', () => {
    const show = (list, options) => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(answer(list));
      return mountPage(options);
    };

    it('is approved as it is, once, by who answers conversations', async () => {
      GoogleBusinessReviewsAPI.approveSuggestion.mockResolvedValue({
        data: answered(7, { text: 'Sugestão 7' }),
      });
      await show([suggested(7)], { admin: false });

      expect(find('suggestion-category').text()).toBe('Crítica');
      expect(find('review-open-reply').exists()).toBe(false);
      find('suggestion-approve').trigger('click');
      await press('suggestion-approve');

      expect(GoogleBusinessReviewsAPI.approveSuggestion.mock.calls).toEqual([
        [7, { text: 'Sugestão 7', version: 'v7' }],
      ]);
      expect(find('suggestion').exists()).toBe(false);
      expect(find('review-reply').text()).toContain('Sugestão 7');
    });

    it('is edited before it goes out', async () => {
      GoogleBusinessReviewsAPI.approveSuggestion.mockResolvedValue({
        data: answered(7, { text: 'Outra' }),
      });
      await show([suggested(7)]);
      await press('suggestion-edit');
      expect(wrapper.find('textarea').element.value).toBe('Sugestão 7');
      expect(find('suggestion').exists()).toBe(false);
      await write('Outra');

      expect(GoogleBusinessReviewsAPI.approveSuggestion).toHaveBeenCalledWith(
        7,
        { text: 'Outra', version: 'v7' }
      );
      expect(GoogleBusinessReviewsAPI.reply).not.toHaveBeenCalled();
    });

    it('is refused: nothing goes to Google and the review still waits', async () => {
      GoogleBusinessReviewsAPI.refuseSuggestion.mockResolvedValue({
        data: review(7),
      });
      await show([suggested(7)]);
      await press('suggestion-refuse');

      expect(GoogleBusinessReviewsAPI.refuseSuggestion).toHaveBeenCalledWith(7);
      expect(find('suggestion').exists()).toBe(false);
      expect(find('review-open-reply').exists()).toBe(true);
    });

    it('says why there is no text, and a person writes', async () => {
      await show([
        suggested(7, {
          status: 'failed',
          category: null,
          text: null,
          error_code: 'content_filtered',
        }),
      ]);

      expect(find('suggestion').text()).toContain('A IA não preparou');
      expect(find('suggestion-note').text()).not.toBe('');
      expect(find('suggestion-approve').exists()).toBe(false);
      expect(find('review-open-reply').exists()).toBe(true);
    });

    it('asks to check on Google when it was not confirmed', async () => {
      GoogleBusinessReviewsAPI.approveSuggestion.mockRejectedValue(
        refusal({
          message: 'O Google não confirmou.',
          code: 'reply_unconfirmed',
          review: suggested(7, { status: 'unconfirmed' }),
        })
      );
      await show([suggested(7)]);
      await press('suggestion-approve');

      expect(find('suggestion').text()).toContain('A conferir no Google');
      expect(find('suggestion-approve').text()).toBe('Publicar de novo');
      expect(GoogleBusinessReviewsAPI.approveSuggestion).toHaveBeenCalledTimes(
        1
      );
    });

    it('is not refused while the answer is on its way', async () => {
      const message = 'Alguém está respondendo esta avaliação agora.';
      GoogleBusinessReviewsAPI.refuseSuggestion.mockRejectedValue(
        refusal({ message, code: 'reply_busy' })
      );
      await show([suggested(7)]);
      await press('suggestion-refuse');

      expect(find('suggestion-note').text()).toBe(message);
      expect(find('suggestion').attributes('data-status')).toBe('waiting');
      expect(alert).not.toHaveBeenCalled();
    });

    it('is only read by who does not answer conversations', async () => {
      await show([suggested(7)], {
        admin: false,
        allowed: false,
        query: { status: 'suggested' },
      });

      expect(find('suggestion-text').text()).toBe('Sugestão 7');
      ['approve', 'edit', 'refuse', 'select'].forEach(action =>
        expect(find(`suggestion-${action}`).exists()).toBe(false)
      );
      expect(find('group').exists()).toBe(false);
    });

    it('shows who wrote an answer that went out alone', async () => {
      await show([answered(7, { by_ai: true, user_name: null })]);

      expect(find('review-reply').text()).toContain('pela IA');
    });

    it('is announced, and so is why the AI stopped', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([review(7)], {
          ai: { active: true, waiting: 3, problem: 'payment_required' },
        })
      );
      await mountPage();
      expect(find('reviews-ai-problem').text()).toContain('Coloque crédito');
      expect(find('reviews-suggested').text()).toContain('3 respostas da IA');
      await press('reviews-show-suggested');

      expect(lastFilters()).toEqual({ status: 'suggested', page: 1 });
      expect(find('reviews-suggested').exists()).toBe(false);
      wrapper.unmount();

      await mountPage({ admin: false });
      expect(find('reviews-ai-problem').text()).toContain('administrador');
    });
  });

  describe('several answers of the AI at once', () => {
    const queue = { query: { status: 'suggested' } };
    const chooseAll = () => find('group-all').find('input').setValue(true);
    const confirm = async () => {
      wrapper
        .findAllComponents({ name: 'Dialog' })
        .find(dialog => dialog.props('title').includes('no Google?'))
        .vm.$emit('confirm');
      await flushPromises();
    };
    beforeEach(() => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([
          suggested(9),
          suggested(8),
          suggested(7),
          suggested(6, { status: 'unconfirmed' }),
          suggested(5, { status: 'failed', text: null }),
        ])
      );
    });

    it('go out one at a time, only after the confirmation', async () => {
      const finish = [];
      GoogleBusinessReviewsAPI.approveSuggestion.mockImplementation(
        id =>
          new Promise(resolve => {
            finish.push(() => resolve({ data: answered(id) }));
          })
      );
      await mountPage(queue);
      await chooseAll();
      expect(find('group').text()).toContain('3 selecionadas');
      await press('group-approve');
      expect(GoogleBusinessReviewsAPI.approveSuggestion).not.toHaveBeenCalled();

      await confirm();
      expect(GoogleBusinessReviewsAPI.approveSuggestion.mock.calls).toEqual([
        [9, { text: 'Sugestão 9', version: 'v9' }],
      ]);
      expect(find('group-progress').text()).toContain('Publicando 1 de 3');
      finish[0]();
      await flushPromises();
      expect(GoogleBusinessReviewsAPI.approveSuggestion).toHaveBeenCalledTimes(
        2
      );

      await press('group-stop');
      finish[1]();
      await flushPromises();
      expect(GoogleBusinessReviewsAPI.approveSuggestion).toHaveBeenCalledTimes(
        2
      );
      expect(find('group-result').text()).toContain('Publicadas: 2 de 3.');
      expect(find('group-result').text()).toContain('1 não foi tentada');
    });

    it('go on after one that is refused, and tell which reason', async () => {
      GoogleBusinessReviewsAPI.approveSuggestion.mockImplementation(id =>
        id === 8
          ? Promise.reject(
              refusal({
                message: 'Já tem resposta.',
                code: 'already_replied',
                review: answered(8),
              })
            )
          : Promise.resolve({ data: answered(id) })
      );
      await mountPage(queue);
      await chooseAll();
      await press('group-approve');
      await confirm();

      expect(GoogleBusinessReviewsAPI.approveSuggestion).toHaveBeenCalledTimes(
        3
      );
      expect(find('group-result').text()).toContain('Publicadas: 2 de 3.');
      expect(find('group-result').text()).toContain(
        'Não deu certo (1): Já tem resposta.'
      );
    });

    it.each([
      [
        'the connection fell',
        refusal({
          message: 'Conecte de novo.',
          code: 'token_required',
          review: suggested(9),
        }),
      ],
      [
        'Google did not confirm',
        refusal({
          message: 'Não confirmou.',
          code: 'reply_unconfirmed',
          review: suggested(9, { status: 'unconfirmed' }),
        }),
      ],
      ['nobody knows what happened', new Error('offline')],
    ])('stop at the first one when %s', async (_, failure) => {
      GoogleBusinessReviewsAPI.approveSuggestion.mockRejectedValue(failure);
      await mountPage(queue);
      await chooseAll();
      await press('group-approve');
      await confirm();

      expect(GoogleBusinessReviewsAPI.approveSuggestion).toHaveBeenCalledTimes(
        1
      );
      expect(find('group-result').text()).toContain('2 não foram tentadas');
    });

    it('stop when the person leaves the list', async () => {
      let finish;
      GoogleBusinessReviewsAPI.approveSuggestion.mockReturnValue(
        new Promise(resolve => {
          finish = resolve;
        })
      );
      await mountPage(queue);
      await chooseAll();
      await press('group-approve');
      await confirm();
      await router.replace({ query: {} });
      finish({ data: answered(9) });
      await flushPromises();

      expect(GoogleBusinessReviewsAPI.approveSuggestion).toHaveBeenCalledTimes(
        1
      );
    });

    it('are refused together, without the one being edited', async () => {
      GoogleBusinessReviewsAPI.refuseSuggestion.mockImplementation(id =>
        Promise.resolve({ data: review(id) })
      );
      await mountPage(queue);
      await chooseAll();
      await all('suggestion-edit')[0].trigger('click');
      await press('group-refuse');

      expect(GoogleBusinessReviewsAPI.refuseSuggestion.mock.calls).toEqual([
        [8],
        [7],
      ]);
      expect(GoogleBusinessReviewsAPI.approveSuggestion).not.toHaveBeenCalled();
    });
  });

  describe('a profile that the login lost', () => {
    const lost = [{ id: 2, title: 'Loja Perdida' }];

    it('says why its reviews are missing and goes to connect again', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(answer([], { lost }));
      await mountPage({ query: { profile: '2' } });

      expect(find('reviews-lost').text()).toContain('Loja Perdida');
      expect(find('reviews-lost').text()).toContain('não vê mais este perfil');
      expect(wrapper.text()).not.toContain('Nenhuma avaliação');
      // The score and the old reviews are of another profile.
      expect(find('reviews-score').exists()).toBe(false);
      expect(find('reviews-old').exists()).toBe(false);
      expect(find('reviews-filter-profile').text()).toContain('Loja Perdida');

      await press('reviews-connect-again');
      expect(router.currentRoute.value).toMatchObject({
        name: 'google_business_profile',
        params: { profileId: '2' },
        query: { tab: 'connection' },
      });
    });

    it('is the explanation when there is no other profile', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([], { profiles: [], lost })
      );
      await mountPage({ admin: false });

      expect(find('reviews-lost').text()).toContain('Peça a um administrador');
      expect(find('reviews-connect-again').exists()).toBe(false);
      expect(find('reviews-no-profile').exists()).toBe(false);
      expect(find('reviews-filter-status').exists()).toBe(false);
    });

    it('stays out of the page of another profile', async () => {
      GoogleBusinessReviewsAPI.get.mockResolvedValue(
        answer([review(7)], { lost })
      );
      await mountPage();
      expect(all('reviews-lost')).toHaveLength(1);
      expect(all('review')).toHaveLength(1);

      await router.replace({ query: { profile: '1' } });
      await flushPromises();
      expect(find('reviews-lost').exists()).toBe(false);
    });
  });

  describe('the old reviews', () => {
    // The dialog is outside of the page.
    const inDialog = id =>
      document.querySelector(`[data-testid="google-old-${id}"]`);
    const dialog = () =>
      wrapper
        .findAllComponents({ name: 'Dialog' })
        .find(({ vm }) => vm.title.includes('avaliações antigas'));
    const confirm = async () => {
      dialog().vm.$emit('confirm');
      await flushPromises();
    };
    const run = (over = {}) => ({
      status: 'running',
      total: 40,
      processed: 10,
      created: 9,
      stopped: null,
      error_code: null,
      cost_cents: 3,
      finished_at: null,
      ...over,
    });

    it('show how many and the cost before anything is asked', async () => {
      GoogleBusinessReviewsAPI.startBacklog.mockResolvedValue(
        backlog({}, run({ processed: 0, created: 0 }))
      );
      await mountPage();
      await press('reviews-old');

      expect(inDialog('count').textContent).toContain('40 avaliações antigas');
      expect(inDialog('cost').textContent).toContain('0,12');
      expect(GoogleBusinessReviewsAPI.startBacklog).not.toHaveBeenCalled();

      await confirm();
      expect(GoogleBusinessReviewsAPI.startBacklog.mock.calls).toEqual([
        [{ profileId: undefined, count: 40 }],
      ]);
      expect(find('old-text').text()).toContain('0 de 40');
    });

    it.each([
      ['there is none', { count: 0 }],
      ['the AI has no key', { problem: 'provider_missing' }],
    ])('cannot be asked for when %s', async (_, estimate) => {
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(backlog(estimate));
      await mountPage();
      await press('reviews-old');

      expect(dialog().props('disableConfirmButton')).toBe(true);
      await confirm();
      expect(GoogleBusinessReviewsAPI.startBacklog).not.toHaveBeenCalled();
    });

    it('can be stopped, and tell why they ended', async () => {
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(backlog({}, run()));
      GoogleBusinessReviewsAPI.cancelBacklog.mockResolvedValue(
        backlog(
          {},
          run({
            status: 'error',
            stopped: 'unauthorized',
            finished_at: 1766001000,
          })
        )
      );
      await mountPage();
      expect(find('old-text').text()).toContain('10 de 40');
      await press('old-stop');

      expect(find('old-text').text()).toContain('9 respostas preparadas');
      expect(find('old-note').text()).toContain('recusou a key');
      await press('old-dismiss');
      expect(find('old-run').exists()).toBe(false);
    });

    it('leave the screen once nothing they wrote waits any more', async () => {
      const done = waiting =>
        run({ status: 'ok', processed: 3, created: 3, total: 3, waiting });
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(
        backlog({}, done(1))
      );
      await mountPage();
      expect(find('old-text').text()).toContain('3 respostas preparadas');

      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(
        backlog({}, done(0))
      );
      emitter.emit(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, {});
      await flushPromises();

      expect(find('old-run').exists()).toBe(false);
    });

    it('tell why when they are stopped before the first one', async () => {
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(
        backlog(
          {},
          run({
            status: 'skipped',
            stopped: 'cancelled',
            skip_reason: 'cancelled',
            processed: 0,
            created: 0,
            finished_at: 1766001000,
          })
        )
      );
      await mountPage();

      expect(find('old-note').text()).toBe('Foi cancelada antes do fim.');
    });

    it('say which other profile the AI is working for, and stop it', async () => {
      const other = { profile_id: 2, profile_title: 'Loja 2' };
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(
        backlog({}, run(other))
      );
      GoogleBusinessReviewsAPI.cancelBacklog.mockResolvedValue(
        backlog({}, run({ ...other, status: 'skipped', stopped: 'cancelled' }))
      );
      await mountPage({ query: { profile: '1' } });
      expect(find('old-text').text()).toContain('de Loja 2: 10 de 40');
      await press('reviews-old');

      expect(inDialog('already').textContent).toContain('respostas de Loja 2');
      expect(dialog().props('disableConfirmButton')).toBe(true);
      inDialog('already-stop').click();
      await flushPromises();

      expect(GoogleBusinessReviewsAPI.cancelBacklog.mock.calls).toEqual([
        [{ profileId: '1' }],
      ]);
      expect(inDialog('already')).toBeNull();
      expect(dialog().props('disableConfirmButton')).toBe(false);
    });

    it('are only for administrators', async () => {
      await mountPage({ admin: false });

      expect(find('reviews-old').exists()).toBe(false);
      expect(GoogleBusinessReviewsAPI.getBacklog).not.toHaveBeenCalled();
    });
  });

  it('hides the reply from who may only see', async () => {
    await mountPage({ admin: false, allowed: false });

    expect(all('review')).toHaveLength(1);
    expect(find('review-open-reply').exists()).toBe(false);
  });

  it('asks the server to read Google again', async () => {
    GoogleBusinessReviewsAPI.sync.mockResolvedValueOnce({});
    await mountPage();
    await press('reviews-sync');
    expect(alert).toHaveBeenLastCalledWith(
      'Buscando no Google. A lista se atualiza sozinha.'
    );

    GoogleBusinessReviewsAPI.sync.mockRejectedValueOnce(
      refusal({ message: 'Conecte de novo.' })
    );
    await press('reviews-sync');
    expect(alert).toHaveBeenLastCalledWith('Conecte de novo.');
  });
});
