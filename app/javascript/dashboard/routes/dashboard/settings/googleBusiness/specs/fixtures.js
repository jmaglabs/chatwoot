// Fictional data only: no real login and no call to Google.
export const store = (over = {}) => ({
  id: 3,
  location_name: 'locations/1',
  title: 'Loja Um',
  address: 'Rua Exemplo, 1',
  lost: false,
  reviews_error: null,
  ai_mode: 'off',
  ai_instructions: null,
  ...over,
});

export const login = (over = {}) => ({
  id: 7,
  google_account: 'Pessoa Google',
  connected_at: '2026-12-18T12:00:00Z',
  connected_by: 'Pessoa Exemplo',
  token_status: 'ok',
  token_error: null,
  profiles_to_check: false,
  profiles: [store()],
  ...over,
});

export const settings = (connections = [], over = {}) => ({
  configured: true,
  ai_problem: null,
  connections,
  ...over,
});

export const refusal = message => ({ response: { data: { message } } });
