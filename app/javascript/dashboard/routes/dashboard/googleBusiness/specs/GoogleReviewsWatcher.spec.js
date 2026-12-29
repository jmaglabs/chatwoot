import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import GoogleReviewsWatcher from '../GoogleReviewsWatcher.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn(), dispatch: vi.fn() }));
const accountId = ref(1);

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId,
    accountScopedRoute: (name, params, query) => ({ name, query }),
  }),
}));

withFullI18n('pt_BR');

const updated = data =>
  emitter.emit(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, data);
const negative = (over = {}) => ({
  account_id: 1,
  negative: { count: 1, rating: 2, profile_title: 'Loja Exemplo', ...over },
});

describe('Google reviews watcher', () => {
  let wrapper;
  beforeEach(async () => {
    vi.clearAllMocks();
    accountId.value = 1;
    wrapper = mount(GoogleReviewsWatcher);
    await flushPromises();
  });
  afterEach(() => wrapper.unmount());

  it('reads the count on start, on each change and in another account', async () => {
    expect(mocks.dispatch).toHaveBeenCalledTimes(1);
    updated({ account_id: 1 });
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    accountId.value = 2;
    await flushPromises();

    expect(mocks.dispatch.mock.calls).toEqual(
      Array(4).fill(['googleBusinessReviews/fetchSummary'])
    );
    expect(mocks.alert).not.toHaveBeenCalled();
  });

  it('tells about a new negative review and opens the ones without a reply', () => {
    updated(negative());

    expect(mocks.alert).toHaveBeenCalledWith(
      'Nova avaliação de 2 estrelas em Loja Exemplo.',
      {
        type: 'link',
        to: {
          name: 'google_business_reviews',
          query: { rating: 'negative', status: 'awaiting' },
        },
        message: 'Ver',
        duration: 8000,
      }
    );
  });

  it('counts the stars and the reviews in the notice', () => {
    updated(negative({ rating: 1 }));
    updated(negative({ count: 3 }));

    expect(mocks.alert.mock.calls.map(([message]) => message)).toEqual([
      'Nova avaliação de 1 estrela em Loja Exemplo.',
      '3 novas avaliações negativas no Google.',
    ]);
  });
});
