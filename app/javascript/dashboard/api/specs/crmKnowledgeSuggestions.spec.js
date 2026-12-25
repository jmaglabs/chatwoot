import CrmKnowledgeSuggestionsAPI from '../crmKnowledgeSuggestions';

describe('#CrmKnowledgeSuggestionsAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/crm/ai-agents');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('lists the queue of every kind', () => {
    CrmKnowledgeSuggestionsAPI.get();
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/knowledge_suggestions'
    );
  });

  it('approves with the edited reason and text', () => {
    CrmKnowledgeSuggestionsAPI.approve(9, {
      title: 'Pedidos de troca',
      content: 'Peça o número do pedido.',
    });
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/knowledge_suggestions/9/approve',
      { title: 'Pedidos de troca', content: 'Peça o número do pedido.' }
    );

    CrmKnowledgeSuggestionsAPI.approve(9);
    expect(axiosMock.post).toHaveBeenLastCalledWith(
      '/api/v1/accounts/7/crm/knowledge_suggestions/9/approve',
      {}
    );
  });

  it('gets the next page of the queue', () => {
    CrmKnowledgeSuggestionsAPI.getMore(90);
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/knowledge_suggestions',
      { params: { before: 90 } }
    );
  });

  it('reviews several at once', () => {
    CrmKnowledgeSuggestionsAPI.bulkReview('reject', [9, 8]);
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/knowledge_suggestions/bulk_review',
      { review: 'reject', ids: [9, 8] }
    );
  });

  it('rejects', () => {
    CrmKnowledgeSuggestionsAPI.reject(9);
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/knowledge_suggestions/9/reject'
    );
  });
});
