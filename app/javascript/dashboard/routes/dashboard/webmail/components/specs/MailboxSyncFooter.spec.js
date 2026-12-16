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
      'vendas@empresa.test: a última sincronização falhou (13:58): o servidor recusou o usuário ou a senha. Confira a senha (ou a senha de app) nas configurações da caixa.'
    );

    await wrapper.find('[data-test="sync-refresh"]').trigger('click');
    expect(wrapper.emitted('refresh')).toHaveLength(1);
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
