<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AdAccounts from './components/AdAccounts.vue';
import SendHistory from './components/SendHistory.vue';

const REFUSED_STATUSES = ['invalid', 'missing_permission'];

const { t, locale } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref(null);
const busy = ref('');
const errors = reactive({});

const newToken = ref('');
const replacingToken = ref(false);
const removeDialog = ref(null);

const testCode = ref('');
const testMode = ref(false);
const testInboxId = ref('');
const lduEnabled = ref(false);
const currency = ref('BRL');
const inboxForms = ref({});

const dateFormatter = computed(
  () =>
    new Intl.DateTimeFormat(String(locale.value || 'en').replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const formatDate = value => {
  if (!value) return '';
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? '' : dateFormatter.value.format(date);
};

const inboxes = computed(() => settings.value?.inboxes || []);
const supportedInboxes = computed(() =>
  inboxes.value.filter(inbox => !inbox.unsupported_reason)
);
const testInboxOptions = computed(() =>
  supportedInboxes.value.map(inbox => ({ value: inbox.id, label: inbox.name }))
);
// With the Conversions API module off, the page still serves the ad costs (Ads
// module): only the token and the ad accounts show.
const capiOn = computed(() => !!settings.value?.module_enabled);
const adsOnly = computed(() => !capiOn.value && !!settings.value?.ads);
// Without the Conversions API, its permissions do not matter for the token.
const tokenStatus = computed(() => {
  const status = settings.value?.token_status || 'missing';
  return adsOnly.value && status === 'missing_permission' ? 'ok' : status;
});
const tokenRefused = computed(() =>
  REFUSED_STATUSES.includes(tokenStatus.value)
);
const permissions = computed(() =>
  [
    ...(adsOnly.value ? [] : settings.value?.required_permissions || []),
    settings.value?.ads?.required_permission,
  ]
    .filter(Boolean)
    .join(', ')
);
const showTokenInput = computed(
  () => !settings.value?.token_configured || replacingToken.value
);
const termsOutdated = computed(
  () => !settings.value?.terms_accepted && !!settings.value?.terms_accepted_at
);

// Why sending is off, in the order the admin has to fix it.
const blockers = computed(() => {
  const data = settings.value;
  if (!data || data.ready) return [];
  const list = [];
  if (!data.token_configured) list.push(t('META_CAPI.STATUS.MISSING_TOKEN'));
  else if (tokenRefused.value) list.push(t('META_CAPI.STATUS.TOKEN_REFUSED'));
  if (!data.terms_accepted) list.push(t('META_CAPI.STATUS.MISSING_TERMS'));
  return list;
});

const summary = computed(() => settings.value?.summary || null);
const lastSentText = computed(() =>
  summary.value?.last_sent_at
    ? t('META_CAPI.STATUS.LAST_SENT', {
        date: formatDate(summary.value.last_sent_at),
      })
    : t('META_CAPI.STATUS.NEVER_SENT')
);
const alertInfo = computed(() => settings.value?.alert || null);

const tokenStatusText = computed(() =>
  t(`META_CAPI.TOKEN.STATUSES.${tokenStatus.value}`)
);

const acceptedText = computed(() => {
  const data = settings.value;
  if (!data?.terms_accepted) return '';
  const date = formatDate(data.terms_accepted_at);
  return data.terms_accepted_by?.name
    ? t('META_CAPI.PRIVACY.ACCEPTED', {
        name: data.terms_accepted_by.name,
        date,
      })
    : t('META_CAPI.PRIVACY.ACCEPTED_NO_NAME', { date });
});

const testResult = computed(() => {
  const data = settings.value;
  if (data?.test_result) return data.test_result;
  if (!data?.last_test?.status) return null;
  return {
    ok: data.last_test.status === 'ok',
    message: data.last_test.message,
  };
});

const applySettings = data => {
  settings.value = data;
  testCode.value = data.test_event_code || '';
  testMode.value = !!data.test_mode;
  lduEnabled.value = !!data.ldu_enabled;
  currency.value = data.currency || 'BRL';
  inboxForms.value = Object.fromEntries(
    (data.inboxes || []).map(inbox => [
      inbox.id,
      { dataset_id: inbox.dataset_id || '', page_id: inbox.page_id || '' },
    ])
  );
  const ids = (data.inboxes || [])
    .filter(inbox => !inbox.unsupported_reason)
    .map(inbox => inbox.id);
  if (!ids.includes(testInboxId.value)) testInboxId.value = ids[0] ?? '';
};

const loadSettings = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await MetaCapiAPI.getSettings();
    applySettings(data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

// Runs one request at a time; errors show next to the section that failed.
const run = async (key, request, successMessage) => {
  if (busy.value) return false;
  busy.value = key;
  errors[key] = '';
  try {
    const { data } = await request();
    applySettings(data);
    if (successMessage) useAlert(successMessage);
    return true;
  } catch (error) {
    errors[key] = error?.response?.data?.message || t('META_CAPI.SAVE_ERROR');
    return false;
  } finally {
    busy.value = '';
  }
};

const toggleEnabled = value =>
  run('status', () => MetaCapiAPI.updateSettings({ enabled: value }));

const saveToken = async () => {
  const token = newToken.value.trim();
  if (!token) return;
  const saved = await run('token', () => MetaCapiAPI.updateSettings({ token }));
  if (saved) {
    newToken.value = '';
    replacingToken.value = false;
  }
};

const cancelReplace = () => {
  newToken.value = '';
  replacingToken.value = false;
};

const checkToken = () => run('token', () => MetaCapiAPI.checkToken());

const confirmRemoveToken = async () => {
  const removed = await run(
    'token',
    () => MetaCapiAPI.updateSettings({ remove_token: true }),
    t('META_CAPI.TOKEN.REMOVED')
  );
  if (removed) removeDialog.value?.close();
};

const saveInbox = inbox =>
  run(
    `inbox-${inbox.id}`,
    () =>
      MetaCapiAPI.updateInbox(inbox.id, {
        dataset_id: inboxForms.value[inbox.id].dataset_id.trim() || null,
        page_id: inboxForms.value[inbox.id].page_id.trim() || null,
      }),
    t('META_CAPI.SAVED')
  );

const toggleInbox = (inbox, value) =>
  run(`inbox-${inbox.id}`, () =>
    MetaCapiAPI.updateInbox(inbox.id, { enabled: value })
  );

const linkDataset = inbox =>
  run(
    `inbox-${inbox.id}`,
    () => MetaCapiAPI.linkDataset(inbox.id),
    t('META_CAPI.INBOXES.LINKED')
  );

const saveTestSettings = () =>
  run(
    'test',
    () =>
      MetaCapiAPI.updateSettings({
        test_event_code: testCode.value.trim() || null,
        test_mode: testMode.value,
      }),
    t('META_CAPI.SAVED')
  );

const sendTestEvent = () => {
  if (!testInboxId.value) return;
  run('test', () => MetaCapiAPI.sendTestEvent(testInboxId.value));
};

const acceptTerms = () =>
  run('privacy', () => MetaCapiAPI.updateSettings({ accept_terms: true }));

const savePrivacy = () =>
  run(
    'privacy',
    () =>
      MetaCapiAPI.updateSettings({
        ldu_enabled: lduEnabled.value,
        currency: currency.value.trim().toUpperCase(),
      }),
    t('META_CAPI.SAVED')
  );

onMounted(loadSettings);
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('META_CAPI.TITLE')"
        :description="t('META_CAPI.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-6 pb-10 max-w-3xl">
        <div
          v-if="isLoading"
          class="flex items-center gap-2 text-n-slate-11 text-body-main"
          data-testid="meta-loading"
        >
          <Spinner />
          {{ t('META_CAPI.LOADING') }}
        </div>

        <div
          v-else-if="loadFailed"
          role="alert"
          class="flex items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
        >
          <span>{{ t('META_CAPI.LOAD_ERROR') }}</span>
          <NextButton
            data-testid="meta-retry"
            :label="t('META_CAPI.RETRY')"
            slate
            faded
            sm
            @click="loadSettings"
          />
        </div>

        <template v-else>
          <!-- Status -->
          <section
            v-if="!adsOnly"
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            data-testid="meta-status"
          >
            <h3 class="text-heading-2 text-n-slate-12 mb-0">
              {{ t('META_CAPI.STATUS.TITLE') }}
            </h3>
            <div
              v-if="!settings.module_enabled"
              role="alert"
              class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main"
              data-testid="meta-module-off"
            >
              {{ t('META_CAPI.STATUS.MODULE_OFF') }}
            </div>
            <p
              class="flex items-center gap-2 text-body-main mb-0"
              :class="settings.ready ? 'text-n-teal-11' : 'text-n-slate-11'"
              data-testid="meta-ready"
            >
              <span
                class="size-4 flex-shrink-0"
                :class="
                  settings.ready
                    ? 'i-lucide-circle-check'
                    : 'i-lucide-circle-off'
                "
              />
              {{
                settings.ready
                  ? t('META_CAPI.STATUS.READY')
                  : t('META_CAPI.STATUS.NOT_READY')
              }}
            </p>
            <ul
              v-if="blockers.length"
              class="list-disc ps-5 m-0 text-body-main text-n-slate-11"
              data-testid="meta-blockers"
            >
              <li v-for="item in blockers" :key="item">{{ item }}</li>
            </ul>
            <div
              v-if="alertInfo"
              role="alert"
              class="flex flex-col gap-1 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
              data-testid="meta-alert"
            >
              <span class="font-medium break-words">
                {{ t(`META_CAPI.STATUS.ALERTS.${alertInfo.kind}`) }}
              </span>
              <span v-if="alertInfo.message" class="break-words">
                {{ alertInfo.message }}
              </span>
            </div>
            <div
              v-if="summary"
              class="flex flex-col gap-1 text-body-main text-n-slate-11"
              data-testid="meta-summary"
            >
              <span class="break-words">{{ lastSentText }}</span>
              <span class="break-words">
                {{
                  t('META_CAPI.STATUS.LAST_DAY', {
                    sent: summary.sent_24h,
                    failed: summary.failed_24h,
                  })
                }}
              </span>
              <span v-if="summary.waiting" class="break-words">
                {{ t('META_CAPI.STATUS.WAITING', { count: summary.waiting }) }}
              </span>
            </div>
            <p
              v-if="settings.test_mode"
              class="text-body-main text-n-amber-11 mb-0"
              data-testid="meta-test-mode-on"
            >
              {{ t('META_CAPI.STATUS.TEST_MODE') }}
            </p>
            <div class="flex items-start justify-between gap-4">
              <div class="flex flex-col gap-1 min-w-0">
                <span class="text-heading-3 text-n-slate-12">
                  {{ t('META_CAPI.STATUS.SWITCH_LABEL') }}
                </span>
                <span class="text-body-main text-n-slate-11">
                  {{ t('META_CAPI.STATUS.SWITCH_HELP') }}
                </span>
              </div>
              <Switch
                :model-value="settings.enabled"
                data-testid="meta-enabled"
                :disabled="!!busy || !settings.module_enabled"
                :aria-label="t('META_CAPI.STATUS.SWITCH_LABEL')"
                @update:model-value="toggleEnabled"
              />
            </div>
            <p
              v-if="errors.status"
              role="alert"
              class="text-body-main text-n-ruby-11 mb-0"
              data-testid="meta-status-error"
            >
              {{ errors.status }}
            </p>
          </section>

          <!-- Connection -->
          <section
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            data-testid="meta-token"
          >
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-2 text-n-slate-12 mb-0">
                {{ t('META_CAPI.TOKEN.TITLE') }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{ t('META_CAPI.TOKEN.DESCRIPTION') }}
              </p>
            </div>
            <div class="flex flex-col gap-1 text-body-main">
              <span
                :class="tokenRefused ? 'text-n-ruby-11' : 'text-n-slate-12'"
                data-testid="meta-token-status"
              >
                {{ tokenStatusText }}
              </span>
              <span
                v-if="settings.token_error && tokenStatus !== 'ok'"
                class="text-n-slate-11 break-words"
                data-testid="meta-token-error"
              >
                {{ settings.token_error }}
              </span>
              <span v-if="settings.token_checked_at" class="text-n-slate-11">
                {{
                  t('META_CAPI.TOKEN.CHECKED_AT', {
                    date: formatDate(settings.token_checked_at),
                  })
                }}
              </span>
              <span class="text-label-small text-n-slate-11 break-words">
                {{ t('META_CAPI.TOKEN.PERMISSIONS', { list: permissions }) }}
              </span>
            </div>

            <form
              v-if="showTokenInput"
              class="flex flex-col gap-2"
              data-testid="meta-token-form"
              @submit.prevent="saveToken"
            >
              <Input
                v-model="newToken"
                type="password"
                autocomplete="off"
                data-testid="meta-token-input"
                :label="t('META_CAPI.TOKEN.LABEL')"
                :placeholder="t('META_CAPI.TOKEN.PLACEHOLDER')"
              />
              <div class="flex flex-wrap gap-2">
                <NextButton
                  type="submit"
                  data-testid="meta-token-save"
                  :label="t('META_CAPI.TOKEN.SAVE')"
                  :is-loading="busy === 'token'"
                  :disabled="!newToken.trim() || !!busy"
                />
                <NextButton
                  v-if="replacingToken"
                  type="button"
                  :label="t('META_CAPI.TOKEN.CANCEL')"
                  slate
                  ghost
                  @click="cancelReplace"
                />
              </div>
            </form>
            <div v-else class="flex flex-wrap gap-2">
              <NextButton
                data-testid="meta-token-check"
                :label="t('META_CAPI.TOKEN.CHECK')"
                slate
                faded
                :is-loading="busy === 'token'"
                :disabled="!!busy"
                @click="checkToken"
              />
              <NextButton
                data-testid="meta-token-replace"
                :label="t('META_CAPI.TOKEN.REPLACE')"
                slate
                ghost
                @click="replacingToken = true"
              />
              <NextButton
                data-testid="meta-token-remove"
                :label="t('META_CAPI.TOKEN.REMOVE')"
                ruby
                ghost
                :disabled="!!busy"
                @click="removeDialog?.open()"
              />
            </div>
            <p
              v-if="errors.token"
              role="alert"
              class="text-body-main text-n-ruby-11 mb-0"
              data-testid="meta-token-save-error"
            >
              {{ errors.token }}
            </p>
          </section>

          <AdAccounts
            v-if="settings.ads"
            :ads="settings.ads"
            :token-configured="settings.token_configured"
            :token-status="settings.token_status"
            :format-date="formatDate"
            @saved="applySettings"
          />

          <!-- Inboxes -->
          <section
            v-if="!adsOnly"
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            data-testid="meta-inboxes"
          >
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-2 text-n-slate-12 mb-0">
                {{ t('META_CAPI.INBOXES.TITLE') }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{ t('META_CAPI.INBOXES.DESCRIPTION') }}
              </p>
            </div>
            <p
              v-if="!inboxes.length"
              class="text-body-main text-n-slate-11 mb-0"
              data-testid="meta-inboxes-empty"
            >
              {{ t('META_CAPI.INBOXES.EMPTY') }}
            </p>
            <div
              v-for="inbox in inboxes"
              :key="inbox.id"
              class="flex flex-col gap-3 rounded-lg bg-n-alpha-1 p-3"
              :data-testid="`meta-inbox-${inbox.id}`"
            >
              <div class="flex items-start justify-between gap-4">
                <div class="flex flex-col gap-1 min-w-0">
                  <span class="text-heading-3 text-n-slate-12 break-words">
                    {{ inbox.name }}
                  </span>
                  <span
                    v-if="inbox.waba_id"
                    class="text-label-small text-n-slate-11 break-words"
                  >
                    {{ t('META_CAPI.INBOXES.WABA', { id: inbox.waba_id }) }}
                  </span>
                </div>
                <Switch
                  v-if="!inbox.unsupported_reason"
                  :model-value="inbox.enabled"
                  :data-testid="`meta-inbox-enabled-${inbox.id}`"
                  :disabled="!!busy"
                  :aria-label="t('META_CAPI.INBOXES.ENABLED_LABEL')"
                  @update:model-value="value => toggleInbox(inbox, value)"
                />
              </div>
              <p
                v-if="inbox.unsupported_reason"
                class="text-body-main text-n-slate-11 mb-0"
                :data-testid="`meta-inbox-reason-${inbox.id}`"
              >
                {{ t(`META_CAPI.INBOXES.REASONS.${inbox.unsupported_reason}`) }}
              </p>
              <template v-else>
                <div class="grid gap-2 sm:grid-cols-2">
                  <Input
                    v-model="inboxForms[inbox.id].dataset_id"
                    inputmode="numeric"
                    :data-testid="`meta-inbox-dataset-${inbox.id}`"
                    :label="t('META_CAPI.INBOXES.DATASET_LABEL')"
                  />
                  <Input
                    v-model="inboxForms[inbox.id].page_id"
                    inputmode="numeric"
                    :data-testid="`meta-inbox-page-${inbox.id}`"
                    :label="t('META_CAPI.INBOXES.PAGE_LABEL')"
                  />
                </div>
                <span
                  v-if="inbox.linked_at"
                  class="text-label-small text-n-slate-11"
                >
                  {{
                    t('META_CAPI.INBOXES.LINKED_AT', {
                      date: formatDate(inbox.linked_at),
                    })
                  }}
                </span>
                <div class="flex flex-wrap gap-2">
                  <NextButton
                    :data-testid="`meta-inbox-save-${inbox.id}`"
                    :label="t('META_CAPI.INBOXES.SAVE')"
                    slate
                    faded
                    sm
                    :disabled="!!busy"
                    @click="saveInbox(inbox)"
                  />
                  <NextButton
                    :data-testid="`meta-inbox-link-${inbox.id}`"
                    :label="t('META_CAPI.INBOXES.LINK')"
                    :title="t('META_CAPI.INBOXES.LINK_HELP')"
                    sm
                    :is-loading="busy === `inbox-${inbox.id}`"
                    :disabled="!!busy || !settings.token_configured"
                    @click="linkDataset(inbox)"
                  />
                </div>
                <p
                  v-if="errors[`inbox-${inbox.id}`]"
                  role="alert"
                  class="text-body-main text-n-ruby-11 mb-0 break-words"
                  :data-testid="`meta-inbox-error-${inbox.id}`"
                >
                  {{ errors[`inbox-${inbox.id}`] }}
                </p>
              </template>
            </div>
          </section>

          <!-- Test event -->
          <section
            v-if="!adsOnly"
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            data-testid="meta-test"
          >
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-2 text-n-slate-12 mb-0">
                {{ t('META_CAPI.TEST.TITLE') }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{ t('META_CAPI.TEST.DESCRIPTION') }}
              </p>
            </div>
            <div class="flex flex-col gap-1">
              <Input
                v-model="testCode"
                data-testid="meta-test-code"
                :label="t('META_CAPI.TEST.CODE_LABEL')"
                :placeholder="t('META_CAPI.TEST.CODE_PLACEHOLDER')"
              />
              <p class="text-label-small text-n-slate-11 mb-0">
                {{ t('META_CAPI.TEST.CODE_HELP') }}
              </p>
            </div>
            <div class="flex items-start justify-between gap-4">
              <div class="flex flex-col gap-1 min-w-0">
                <span class="text-heading-3 text-n-slate-12">
                  {{ t('META_CAPI.TEST.MODE_LABEL') }}
                </span>
                <span class="text-body-main text-n-slate-11">
                  {{ t('META_CAPI.TEST.MODE_HELP') }}
                </span>
              </div>
              <Switch
                v-model="testMode"
                data-testid="meta-test-mode"
                :aria-label="t('META_CAPI.TEST.MODE_LABEL')"
              />
            </div>
            <div>
              <NextButton
                data-testid="meta-test-save"
                :label="t('META_CAPI.TEST.SAVE')"
                slate
                faded
                sm
                :disabled="!!busy"
                @click="saveTestSettings"
              />
            </div>
            <div
              v-if="testInboxOptions.length"
              class="flex flex-wrap items-end gap-2"
            >
              <label
                class="flex flex-col gap-1 text-label-small text-n-slate-12"
              >
                {{ t('META_CAPI.TEST.INBOX_LABEL') }}
                <Select
                  v-model="testInboxId"
                  data-testid="meta-test-inbox"
                  :options="testInboxOptions"
                  :aria-label="t('META_CAPI.TEST.INBOX_LABEL')"
                />
              </label>
              <NextButton
                data-testid="meta-test-send"
                :label="t('META_CAPI.TEST.SEND')"
                icon="i-lucide-send"
                :is-loading="busy === 'test'"
                :disabled="!!busy || !testInboxId || !settings.terms_accepted"
                @click="sendTestEvent"
              />
            </div>
            <p
              v-if="!settings.terms_accepted"
              class="text-label-small text-n-amber-11 mb-0"
              data-testid="meta-test-terms"
            >
              {{ t('META_CAPI.TEST.TERMS_FIRST') }}
            </p>
            <div
              v-if="testResult"
              role="status"
              class="flex flex-col gap-1 rounded-xl px-4 py-3 text-body-main"
              :class="
                testResult.ok
                  ? 'bg-n-teal-3 text-n-teal-11'
                  : 'bg-n-ruby-3 text-n-ruby-11'
              "
              data-testid="meta-test-result"
            >
              <span class="font-medium">
                {{
                  testResult.ok
                    ? t('META_CAPI.TEST.OK')
                    : t('META_CAPI.TEST.FAILED')
                }}
              </span>
              <span v-if="testResult.message" class="break-words">
                {{ testResult.message }}
              </span>
              <span
                v-if="settings.last_test?.at"
                class="text-label-small opacity-80"
              >
                {{
                  t('META_CAPI.TEST.LAST', {
                    date: formatDate(settings.last_test.at),
                  })
                }}
              </span>
            </div>
            <p
              v-if="errors.test"
              role="alert"
              class="text-body-main text-n-ruby-11 mb-0"
              data-testid="meta-test-error"
            >
              {{ errors.test }}
            </p>
          </section>

          <!-- Privacy -->
          <section
            v-if="!adsOnly"
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            data-testid="meta-privacy"
          >
            <h3 class="text-heading-2 text-n-slate-12 mb-0">
              {{ t('META_CAPI.PRIVACY.TITLE') }}
            </h3>
            <p class="text-body-main text-n-slate-11 mb-0">
              {{ t('META_CAPI.PRIVACY.TERMS') }}
            </p>
            <p
              v-if="settings.terms_accepted"
              class="text-body-main text-n-teal-11 mb-0"
              data-testid="meta-terms-accepted"
            >
              {{ acceptedText }}
            </p>
            <template v-else>
              <p
                v-if="termsOutdated"
                class="text-body-main text-n-amber-11 mb-0"
                data-testid="meta-terms-outdated"
              >
                {{ t('META_CAPI.PRIVACY.OUTDATED') }}
              </p>
              <div>
                <NextButton
                  data-testid="meta-terms-accept"
                  :label="t('META_CAPI.PRIVACY.ACCEPT')"
                  :is-loading="busy === 'privacy'"
                  :disabled="!!busy"
                  @click="acceptTerms"
                />
              </div>
            </template>
            <div class="flex items-start justify-between gap-4">
              <div class="flex flex-col gap-1 min-w-0">
                <span class="text-heading-3 text-n-slate-12">
                  {{ t('META_CAPI.PRIVACY.LDU_LABEL') }}
                </span>
                <span class="text-body-main text-n-slate-11">
                  {{ t('META_CAPI.PRIVACY.LDU_HELP') }}
                </span>
              </div>
              <Switch
                v-model="lduEnabled"
                data-testid="meta-ldu"
                :aria-label="t('META_CAPI.PRIVACY.LDU_LABEL')"
              />
            </div>
            <Input
              v-model="currency"
              class="max-w-32"
              data-testid="meta-currency"
              :label="t('META_CAPI.PRIVACY.CURRENCY_LABEL')"
            />
            <div>
              <NextButton
                data-testid="meta-privacy-save"
                :label="t('META_CAPI.PRIVACY.SAVE')"
                slate
                faded
                sm
                :disabled="!!busy"
                @click="savePrivacy"
              />
            </div>
            <p
              v-if="errors.privacy"
              role="alert"
              class="text-body-main text-n-ruby-11 mb-0"
              data-testid="meta-privacy-error"
            >
              {{ errors.privacy }}
            </p>
          </section>

          <SendHistory v-if="!adsOnly" :events="settings.events || []" />
        </template>
      </div>

      <Dialog
        ref="removeDialog"
        :title="t('META_CAPI.TOKEN.REMOVE_TITLE')"
        :description="t('META_CAPI.TOKEN.REMOVE_DESCRIPTION')"
        :confirm-button-label="t('META_CAPI.TOKEN.REMOVE_CONFIRM')"
        :is-loading="busy === 'token'"
        data-testid="meta-remove-dialog"
        @confirm="confirmRemoveToken"
      />
    </template>
  </SettingsLayout>
</template>
