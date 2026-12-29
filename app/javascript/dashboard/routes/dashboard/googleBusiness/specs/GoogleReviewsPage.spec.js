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
vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/api/googleBusinessReviews', () => ({
  default: {
    get: vi.fn(),
    sync: vi.fn(),
    reply: vi.fn(),
    editReply: vi.fn(),
    deleteReply: vi.fn(),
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
const answer = (payload, { next = null, profiles = [profile(1)] } = {}) => ({
  data: { payload, meta: { next_page: next, profiles } },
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

      wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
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
      wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
      await flushPromises();

      expect(alert).toHaveBeenCalledWith('O Google não respondeu.');
      expect(find('review-reply').exists()).toBe(true);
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
