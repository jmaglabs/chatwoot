import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/webmail.json';
import MailboxSyncFooter from '../MailboxSyncFooter.vue';

const toUnix = isoDate => Math.floor(new Date(isoDate).getTime() / 1000);

const i18n = () =>
  createI18n({ legacy: false, locale: 'pt_BR', messages: { pt_BR: ptBR } });

const healthy = {
  id: 1,
  name: 'Contato',
  email: 'contato@empresa.test',
  sync: {
    last_success_at: toUnix('2026-12-16T13:55:00Z'),
    last_error_at: null,
    error: null,
  },
};

const failing = {
  id: 2,
  name: 'Vendas',
  email: 'vendas@empresa.test',
  sync: {
    last_success_at: toUnix('2026-12-15T21:40:00Z'),
    last_error_at: toUnix('2026-12-16T13:58:00Z'),
    error: 'auth',
    failing_since: toUnix('2026-12-16T13:05:00Z'),
    next_attempt_at: toUnix('2026-12-16T14:19:00Z'),
  },
};

const mountFooter = props =>
  mount(MailboxSyncFooter, { props, global: { plugins: [i18n()] } });

describe('MailboxSyncFooter', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-12-16T14:00:00Z'));
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('shows the last sync of the selected account with its time', () => {
    const wrapper = mountFooter({ accounts: [healthy] });

    expect(wrapper.find('[data-test="sync-status"]').text()).toMatch(
      /^Última sincronização: há 5 min\.? \(13:55\)$/
    );
    expect(wrapper.find('[data-test="sync-failure"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="sync-refresh"]').exists()).toBe(false);
  });

  it('shows one line per account in all accounts, with the failure reason and refresh', async () => {
    const wrapper = mountFooter({
      accounts: [healthy, failing, { id: 3, name: 'Sem IMAP' }],
      showAccount: true,
    });

    expect(wrapper.findAll('li')).toHaveLength(2);
    const line = wrapper.find('[data-test="sync-line-2"]');
    expect(line.text()).toContain('vendas@empresa.test: última sincronização');
    expect(line.find('[data-test="sync-failure"]').text()).toBe(
      'vendas@empresa.test: a sincronização falha desde 13:05: o servidor de e-mail recusou o login. Se a conta entra com senha, confira o usuário e a senha (ou a senha de app) nas configurações de IMAP. Se estiver tudo certo, o provedor pode estar limitando os acessos desta conta. Próxima tentativa: 14:19.'
    );

    await wrapper.find('[data-test="sync-refresh"]').trigger('click');
    expect(wrapper.emitted('refresh')).toHaveLength(1);
  });

  it('says what to do when the mail server keeps refusing to open the mailbox', () => {
    const wrapper = mountFooter({
      accounts: [{ ...failing, sync: { ...failing.sync, error: 'server' } }],
    });

    expect(wrapper.find('[data-test="sync-failure"]').text()).toBe(
      'A sincronização falha desde 13:05: o servidor de e-mail recusou a leitura da caixa de e-mail. Confira no provedor se a conta está ativa, com o acesso por IMAP liberado e sem bloqueio por excesso de acessos. Próxima tentativa: 14:19.'
    );
  });

  it('announces no attempt that is already past or that does not wait', () => {
    const past = toUnix('2026-12-16T13:59:00Z');
    const sync = next => ({ ...failing.sync, next_attempt_at: next });
    const failure = next =>
      mountFooter({ accounts: [{ ...failing, sync: sync(next) }] })
        .find('[data-test="sync-failure"]')
        .text();

    expect(failure(past)).not.toContain('Próxima tentativa');
    expect(failure(null)).not.toContain('Próxima tentativa');
  });

  it('falls back to the time of the last failure when the start is unknown', () => {
    const wrapper = mountFooter({
      accounts: [
        {
          ...failing,
          sync: {
            ...failing.sync,
            error: 'reauthorization',
            failing_since: null,
            next_attempt_at: null,
          },
        },
      ],
    });

    expect(wrapper.find('[data-test="sync-failure"]').text()).toBe(
      'A sincronização falha desde 13:58: a conta precisa ser conectada de novo nas configurações da conexão.'
    );
  });

  it('says when an account never synced', () => {
    const wrapper = mountFooter({
      accounts: [{ ...healthy, sync: { last_success_at: null, error: null } }],
    });
    expect(wrapper.find('[data-test="sync-status"]').text()).toBe(
      'Ainda não sincronizou'
    );
  });

  it('keeps the elapsed time moving', async () => {
    const wrapper = mountFooter({ accounts: [healthy] });
    vi.advanceTimersByTime(5 * 60 * 1000);
    await wrapper.vm.$nextTick();
    expect(wrapper.find('[data-test="sync-status"]').text()).toMatch(
      /há 10 min/
    );
  });
});
