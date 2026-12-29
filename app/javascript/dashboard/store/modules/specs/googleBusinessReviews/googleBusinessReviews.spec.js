import { createStore } from 'vuex';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import googleBusinessReviews from '../../googleBusinessReviews';

vi.mock('dashboard/api/googleBusinessReviews', () => ({
  default: { getSummary: vi.fn() },
}));

const summary = { available: true, awaiting: 4, negative_awaiting: 2 };

describe('googleBusinessReviews store', () => {
  let store;
  let accountId;
  const fetchSummary = () =>
    store.dispatch('googleBusinessReviews/fetchSummary');
  const shown = () => [
    store.getters['googleBusinessReviews/isAvailable'],
    store.getters['googleBusinessReviews/getAwaitingCount'],
    store.getters['googleBusinessReviews/getNegativeAwaitingCount'],
  ];

  beforeEach(() => {
    vi.resetAllMocks();
    accountId = 1;
    store = createStore({
      modules: {
        session: { getters: { getCurrentAccountId: () => accountId } },
        googleBusinessReviews: {
          ...googleBusinessReviews,
          state: () => ({ ...googleBusinessReviews.state }),
        },
      },
    });
  });

  it('starts empty and keeps the last count when a reading fails', async () => {
    expect(shown()).toEqual([false, 0, 0]);
    GoogleBusinessReviewsAPI.getSummary.mockResolvedValueOnce({
      data: summary,
    });
    await fetchSummary();
    expect(shown()).toEqual([true, 4, 2]);

    GoogleBusinessReviewsAPI.getSummary.mockRejectedValueOnce(new Error());
    await fetchSummary();
    expect(shown()).toEqual([true, 4, 2]);
  });

  it('never shows the count of another account', async () => {
    GoogleBusinessReviewsAPI.getSummary.mockResolvedValueOnce({
      data: summary,
    });
    await fetchSummary();

    let answerLate;
    GoogleBusinessReviewsAPI.getSummary.mockReturnValueOnce(
      new Promise(resolve => {
        answerLate = resolve;
      })
    );
    const late = fetchSummary();
    store.commit('googleBusinessReviews/SET_GOOGLE_REVIEWS_SUMMARY', {
      accountId: 2,
      summary: { available: false, awaiting: 0, negative_awaiting: 0 },
    });
    answerLate({ data: summary });
    await late;

    expect(shown()).toEqual([false, 0, 0]);
  });
});
