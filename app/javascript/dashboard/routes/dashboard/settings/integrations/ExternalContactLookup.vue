<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import ExternalContactLookupAPI from 'dashboard/api/integrations/externalContactLookup';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import ExternalLookupResult from '../../conversation/contact/externalLookup/ExternalLookupResult.vue';
import {
  NODE_SAMPLE,
  PHP_SAMPLE,
  RESPONSE_FOUND_SAMPLE,
  RESPONSE_NOT_FOUND_SAMPLE,
  buildAiPrompt,
  curlSample,
} from './externalContactLookup/guide';

const { t, locale } = useI18n();
const store = useStore();

const loading = ref(true);
const loadError = ref(false);
const settings = ref(null);
const form = reactive({ enabled: false, systemName: '', endpointUrl: '' });
const formErrors = reactive({ systemName: '', endpointUrl: '' });
const saveError = ref('');
const saving = ref(false);
const showToken = ref(false);
const regenerating = ref(false);
const regenerateDialog = ref(null);
const testForm = reactive({ phone: '', email: '', identifier: '' });
const testing = ref(false);
const testResult = ref(null);
const testError = ref('');

const available = computed(() => settings.value?.available !== false);
const configured = computed(() => !!settings.value?.configured);
const token = computed(() => settings.value?.access_token || '');
const maskedToken = computed(() =>
  token.value ? `${token.value.slice(0, 4)}${'•'.repeat(20)}` : ''
);

const applySettings = data => {
  settings.value = data;
  form.enabled = !!data.enabled;
  form.systemName = data.system_name || '';
  form.endpointUrl = data.endpoint_url || '';
};

const refreshIntegrationList = () =>
  store.dispatch('integrations/get').catch(() => {});

onMounted(async () => {
  try {
    const { data } = await ExternalContactLookupAPI.get();
    applySettings(data);
  } catch {
    loadError.value = true;
  } finally {
    loading.value = false;
  }
});

const serverMessage = error => {
  const data = error?.response?.data || {};
  const message = data.message || data.error;
  if (Array.isArray(message)) return message.join(' ');
  if (data.error === 'encryption_unavailable')
    return t('EXTERNAL_CONTACT_LOOKUP.UNAVAILABLE');
  return typeof message === 'string' ? message : '';
};

const validate = () => {
  const name = form.systemName.trim();
  const url = form.endpointUrl.trim();
  formErrors.systemName =
    !name || name.length > 60
      ? t('EXTERNAL_CONTACT_LOOKUP.FORM.SYSTEM_NAME_REQUIRED')
      : '';
  formErrors.endpointUrl = /^https?:\/\/\S+$/i.test(url)
    ? ''
    : t('EXTERNAL_CONTACT_LOOKUP.FORM.ENDPOINT_URL_INVALID');
  return !formErrors.systemName && !formErrors.endpointUrl;
};

const save = async () => {
  saveError.value = '';
  if (!validate()) return;

  saving.value = true;
  try {
    const { data } = await ExternalContactLookupAPI.update({
      enabled: form.enabled,
      systemName: form.systemName.trim(),
      endpointUrl: form.endpointUrl.trim(),
    });
    applySettings(data);
    useAlert(t('EXTERNAL_CONTACT_LOOKUP.FORM.SAVED'));
    refreshIntegrationList();
  } catch (error) {
    saveError.value =
      serverMessage(error) || t('EXTERNAL_CONTACT_LOOKUP.FORM.SAVE_ERROR');
  } finally {
    saving.value = false;
  }
};

const copy = async (text, message) => {
  await copyTextToClipboard(text);
  useAlert(message);
};

const copyToken = () =>
  copy(token.value, t('EXTERNAL_CONTACT_LOOKUP.TOKEN.COPIED'));

const regenerateToken = async () => {
  regenerating.value = true;
  try {
    const { data } = await ExternalContactLookupAPI.regenerateToken();
    applySettings(data);
    showToken.value = true;
    useAlert(t('EXTERNAL_CONTACT_LOOKUP.TOKEN.REGENERATED'));
  } catch {
    useAlert(t('EXTERNAL_CONTACT_LOOKUP.TOKEN.REGENERATE_ERROR'));
  } finally {
    regenerating.value = false;
    regenerateDialog.value?.close();
  }
};

const TEST_INPUT_ERRORS = {
  invalid_phone: 'EXTERNAL_CONTACT_LOOKUP.TEST.INVALID_PHONE',
  invalid_email: 'EXTERNAL_CONTACT_LOOKUP.TEST.INVALID_EMAIL',
  missing_test_data: 'EXTERNAL_CONTACT_LOOKUP.TEST.MISSING_TEST_DATA',
};

const runTest = async () => {
  testResult.value = null;
  testError.value = '';
  if (
    !testForm.phone.trim() &&
    !testForm.email.trim() &&
    !testForm.identifier.trim()
  ) {
    testError.value = t(TEST_INPUT_ERRORS.missing_test_data);
    return;
  }

  testing.value = true;
  try {
    const { data } = await ExternalContactLookupAPI.test({
      phone: testForm.phone.trim(),
      email: testForm.email.trim(),
      identifier: testForm.identifier.trim(),
    });
    testResult.value = data;
  } catch (error) {
    const code = error?.response?.data?.error;
    testError.value = TEST_INPUT_ERRORS[code]
      ? t(TEST_INPUT_ERRORS[code])
      : serverMessage(error) ||
        t('EXTERNAL_CONTACT_LOOKUP.ERRORS.request_failed');
  } finally {
    testing.value = false;
  }
};

const KNOWN_ERRORS = [
  'unsafe_url',
  'timeout',
  'connection',
  'unauthorized',
  'too_large',
  'not_json',
  'too_many_redirects',
  'http_status',
  'contract_invalid_json',
  'contract_not_an_object',
  'contract_missing_found',
  'contract_found_not_boolean',
  'contract_missing_name',
  'contract_fields_not_a_list',
];

const testSummary = computed(() => {
  const result = testResult.value;
  if (!result) return null;
  const duration = result.duration_ms ?? 0;
  if (result.status === 'found')
    return {
      tone: 'success',
      text: t('EXTERNAL_CONTACT_LOOKUP.TEST.RESULT_FOUND', { duration }),
    };
  if (result.status === 'not_found')
    return {
      tone: 'success',
      text: t('EXTERNAL_CONTACT_LOOKUP.TEST.RESULT_NOT_FOUND', { duration }),
    };

  const code = KNOWN_ERRORS.includes(result.error_code)
    ? result.error_code
    : 'unknown';
  return {
    tone: 'error',
    text: t('EXTERNAL_CONTACT_LOOKUP.TEST.RESULT_ERROR', { duration }),
    detail: t(`EXTERNAL_CONTACT_LOOKUP.ERRORS.${code}`, {
      status: result.http_status,
    }),
  };
});

const testWarnings = computed(() =>
  (testResult.value?.warnings || []).map(warning =>
    t(`EXTERNAL_CONTACT_LOOKUP.WARNINGS.${warning.code}`, warning)
  )
);

const sentParams = computed(() =>
  (testResult.value?.sent_params || []).join(', ')
);

const codeSamples = computed(() => [
  {
    key: 'node',
    title: t('EXTERNAL_CONTACT_LOOKUP.GUIDE.EXAMPLE_NODE'),
    code: NODE_SAMPLE,
  },
  {
    key: 'php',
    title: t('EXTERNAL_CONTACT_LOOKUP.GUIDE.EXAMPLE_PHP'),
    code: PHP_SAMPLE,
  },
  {
    key: 'curl',
    title: t('EXTERNAL_CONTACT_LOOKUP.GUIDE.EXAMPLE_CURL'),
    code: curlSample(form.endpointUrl.trim()),
  },
]);

const copyCode = code => copy(code, t('EXTERNAL_CONTACT_LOOKUP.GUIDE.COPIED'));

const copyAiPrompt = () =>
  copy(
    buildAiPrompt({
      locale: locale.value,
      endpointUrl: form.endpointUrl.trim(),
    }),
    t('EXTERNAL_CONTACT_LOOKUP.GUIDE.COPY_AI_DONE')
  );

const TIPS = [
  'TIP_TOKEN',
  'TIP_NINTH_DIGIT',
  'TIP_MINIMAL',
  'TIP_LIMITS',
  'TIP_LOGS',
];
const COMMON_ERRORS = [
  'COMMON_ERROR_401',
  'COMMON_ERROR_HTML',
  'COMMON_ERROR_FOUND',
  'COMMON_ERROR_PHONE',
];
</script>

<template>
  <SettingsLayout :is-loading="loading">
    <template #header>
      <BaseSettingsHeader
        :title="t('EXTERNAL_CONTACT_LOOKUP.TITLE')"
        :description="t('EXTERNAL_CONTACT_LOOKUP.DESCRIPTION')"
        :back-button-label="t('INTEGRATION_SETTINGS.HEADER')"
      />
    </template>
    <template #body>
      <div
        class="flex flex-col gap-6 w-full min-w-0 text-n-slate-12"
        data-testid="external-lookup-settings"
      >
        <p v-if="loadError" role="alert" class="m-0 text-n-ruby-11">
          {{ t('EXTERNAL_CONTACT_LOOKUP.LOAD_ERROR') }}
        </p>
        <p
          v-else-if="settings && !available"
          role="status"
          class="m-0 p-4 rounded-xl bg-n-amber-2 text-n-amber-11 outline outline-1 outline-n-amber-4 break-words"
          data-testid="external-lookup-unavailable"
        >
          {{ t('EXTERNAL_CONTACT_LOOKUP.UNAVAILABLE') }}
        </p>

        <template v-if="settings && available">
          <section
            class="flex flex-col gap-4 p-4 sm:p-6 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
          >
            <h3 class="m-0 text-base font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.FORM.TITLE') }}
            </h3>
            <div class="flex items-start gap-3">
              <Switch
                v-model="form.enabled"
                class="mt-1"
                data-testid="external-lookup-enabled"
              />
              <div class="flex flex-col min-w-0">
                <span class="text-sm font-medium">
                  {{ t('EXTERNAL_CONTACT_LOOKUP.FORM.ENABLED') }}
                </span>
                <span class="text-sm text-n-slate-11 break-words">
                  {{ t('EXTERNAL_CONTACT_LOOKUP.FORM.ENABLED_HELP') }}
                </span>
              </div>
            </div>
            <div class="flex flex-col gap-1 min-w-0">
              <Input
                v-model="form.systemName"
                :label="t('EXTERNAL_CONTACT_LOOKUP.FORM.SYSTEM_NAME')"
                :placeholder="
                  t('EXTERNAL_CONTACT_LOOKUP.FORM.SYSTEM_NAME_PLACEHOLDER')
                "
                :message-type="formErrors.systemName ? 'error' : 'info'"
                data-testid="external-lookup-system-name"
              />
              <p
                class="m-0 text-label-small break-words"
                :class="
                  formErrors.systemName ? 'text-n-ruby-11' : 'text-n-slate-11'
                "
                :role="formErrors.systemName ? 'alert' : undefined"
              >
                {{
                  formErrors.systemName ||
                  t('EXTERNAL_CONTACT_LOOKUP.FORM.SYSTEM_NAME_HELP')
                }}
              </p>
            </div>
            <div class="flex flex-col gap-1 min-w-0">
              <Input
                v-model="form.endpointUrl"
                type="url"
                :label="t('EXTERNAL_CONTACT_LOOKUP.FORM.ENDPOINT_URL')"
                :placeholder="
                  t('EXTERNAL_CONTACT_LOOKUP.FORM.ENDPOINT_URL_PLACEHOLDER')
                "
                :message-type="formErrors.endpointUrl ? 'error' : 'info'"
                data-testid="external-lookup-endpoint-url"
              />
              <p
                class="m-0 text-label-small break-words"
                :class="
                  formErrors.endpointUrl ? 'text-n-ruby-11' : 'text-n-slate-11'
                "
                :role="formErrors.endpointUrl ? 'alert' : undefined"
              >
                {{
                  formErrors.endpointUrl ||
                  t('EXTERNAL_CONTACT_LOOKUP.FORM.ENDPOINT_URL_HELP')
                }}
              </p>
            </div>
            <p
              v-if="saveError"
              role="alert"
              class="m-0 text-sm text-n-ruby-11 break-words"
              data-testid="external-lookup-save-error"
            >
              {{ saveError }}
            </p>
            <Button
              class="self-start"
              :label="t('EXTERNAL_CONTACT_LOOKUP.FORM.SAVE')"
              :is-loading="saving"
              :disabled="saving"
              data-testid="external-lookup-save"
              @click="save"
            />
          </section>

          <section
            class="flex flex-col gap-3 p-4 sm:p-6 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
          >
            <h3 class="m-0 text-base font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.TOKEN.TITLE') }}
            </h3>
            <p class="m-0 text-sm text-n-slate-11 break-words">
              {{ t('EXTERNAL_CONTACT_LOOKUP.TOKEN.HELP') }}
            </p>
            <template v-if="token">
              <code
                class="block w-full px-3 py-2 rounded-lg bg-n-alpha-2 text-sm [overflow-wrap:anywhere]"
                data-testid="external-lookup-token"
              >
                {{ showToken ? token : maskedToken }}
              </code>
              <div class="flex flex-wrap gap-2">
                <Button
                  :label="
                    showToken
                      ? t('EXTERNAL_CONTACT_LOOKUP.TOKEN.HIDE')
                      : t('EXTERNAL_CONTACT_LOOKUP.TOKEN.SHOW')
                  "
                  :icon="showToken ? 'i-lucide-eye-off' : 'i-lucide-eye'"
                  slate
                  faded
                  sm
                  @click="showToken = !showToken"
                />
                <Button
                  :label="t('EXTERNAL_CONTACT_LOOKUP.TOKEN.COPY')"
                  icon="i-lucide-copy"
                  slate
                  faded
                  sm
                  @click="copyToken"
                />
                <Button
                  :label="t('EXTERNAL_CONTACT_LOOKUP.TOKEN.REGENERATE')"
                  icon="i-lucide-rotate-ccw"
                  ruby
                  faded
                  sm
                  :disabled="regenerating"
                  data-testid="external-lookup-regenerate"
                  @click="regenerateDialog?.open()"
                />
              </div>
            </template>
            <p v-else class="m-0 text-sm text-n-slate-11">
              {{ t('EXTERNAL_CONTACT_LOOKUP.TOKEN.EMPTY') }}
            </p>
          </section>

          <section
            class="flex flex-col gap-3 p-4 sm:p-6 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
          >
            <h3 class="m-0 text-base font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.TEST.TITLE') }}
            </h3>
            <p class="m-0 text-sm text-n-slate-11 break-words">
              {{
                configured
                  ? t('EXTERNAL_CONTACT_LOOKUP.TEST.HELP')
                  : t('EXTERNAL_CONTACT_LOOKUP.TEST.SAVE_FIRST')
              }}
            </p>
            <div class="grid grid-cols-1 md:grid-cols-3 gap-3">
              <Input
                v-model="testForm.phone"
                type="tel"
                :label="t('EXTERNAL_CONTACT_LOOKUP.TEST.PHONE')"
                :placeholder="
                  t('EXTERNAL_CONTACT_LOOKUP.TEST.PHONE_PLACEHOLDER')
                "
                :disabled="!configured"
              />
              <Input
                v-model="testForm.email"
                type="email"
                :label="t('EXTERNAL_CONTACT_LOOKUP.TEST.EMAIL')"
                :placeholder="
                  t('EXTERNAL_CONTACT_LOOKUP.TEST.EMAIL_PLACEHOLDER')
                "
                :disabled="!configured"
              />
              <Input
                v-model="testForm.identifier"
                :label="t('EXTERNAL_CONTACT_LOOKUP.TEST.IDENTIFIER')"
                :placeholder="
                  t('EXTERNAL_CONTACT_LOOKUP.TEST.IDENTIFIER_PLACEHOLDER')
                "
                :disabled="!configured"
              />
            </div>
            <Button
              class="self-start"
              :label="t('EXTERNAL_CONTACT_LOOKUP.TEST.RUN')"
              icon="i-lucide-plug-zap"
              :is-loading="testing"
              :disabled="testing || !configured"
              data-testid="external-lookup-test"
              @click="runTest"
            />
            <p
              v-if="testError"
              role="alert"
              class="m-0 text-sm text-n-ruby-11 break-words"
            >
              {{ testError }}
            </p>
            <div
              v-if="testSummary"
              class="flex flex-col gap-3 p-3 rounded-lg outline outline-1 -outline-offset-1 min-w-0"
              :class="
                testSummary.tone === 'success'
                  ? 'bg-n-teal-2 outline-n-teal-4'
                  : 'bg-n-ruby-2 outline-n-ruby-4'
              "
              role="status"
              data-testid="external-lookup-test-result"
            >
              <p
                class="m-0 text-sm font-medium break-words"
                :class="
                  testSummary.tone === 'success'
                    ? 'text-n-teal-11'
                    : 'text-n-ruby-11'
                "
              >
                {{ testSummary.text }}
              </p>
              <p v-if="testSummary.detail" class="m-0 text-sm break-words">
                {{ testSummary.detail }}
              </p>
              <p v-if="sentParams" class="m-0 text-xs text-n-slate-11">
                {{
                  t('EXTERNAL_CONTACT_LOOKUP.TEST.SENT', { params: sentParams })
                }}
              </p>
              <div v-if="testWarnings.length" class="flex flex-col gap-1">
                <span class="text-sm font-medium text-n-amber-11">
                  {{ t('EXTERNAL_CONTACT_LOOKUP.TEST.WARNINGS_TITLE') }}
                </span>
                <ul class="m-0 ps-5 list-disc text-sm">
                  <li
                    v-for="(warning, index) in testWarnings"
                    :key="index"
                    class="break-words"
                  >
                    {{ warning }}
                  </li>
                </ul>
              </div>
              <div
                v-if="testResult.status === 'found' && testResult.data"
                class="flex flex-col gap-2 p-3 rounded-lg bg-n-solid-1 min-w-0"
              >
                <span class="text-xs text-n-slate-11">
                  {{ t('EXTERNAL_CONTACT_LOOKUP.TEST.PREVIEW') }}
                </span>
                <ExternalLookupResult :data="testResult.data" />
              </div>
            </div>
          </section>
        </template>

        <section
          v-if="settings"
          class="flex flex-col gap-4 p-4 sm:p-6 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
          data-testid="external-lookup-guide"
        >
          <div class="flex flex-wrap items-start justify-between gap-3">
            <div class="flex flex-col gap-1 min-w-0 flex-1 basis-60">
              <h3 class="m-0 text-base font-medium">
                {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.TITLE') }}
              </h3>
              <p class="m-0 text-sm text-n-slate-11 break-words">
                {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.INTRO') }}
              </p>
            </div>
            <Button
              :label="t('EXTERNAL_CONTACT_LOOKUP.GUIDE.COPY_AI')"
              :title="t('EXTERNAL_CONTACT_LOOKUP.GUIDE.COPY_AI_HELP')"
              icon="i-lucide-sparkles"
              sm
              data-testid="external-lookup-copy-ai"
              @click="copyAiPrompt"
            />
          </div>
          <p class="m-0 text-xs text-n-slate-11 break-words">
            {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.COPY_AI_HELP') }}
          </p>

          <div class="flex flex-col gap-1">
            <h4 class="m-0 text-sm font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.STEP_1_TITLE') }}
            </h4>
            <p class="m-0 text-sm text-n-slate-11 break-words">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.STEP_1_TEXT') }}
            </p>
          </div>

          <div class="flex flex-col gap-2">
            <h4 class="m-0 text-sm font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.STEP_2_TITLE') }}
            </h4>
            <p class="m-0 text-sm text-n-slate-11 break-words">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.STEP_2_TEXT') }}
            </p>
            <p class="m-0 text-sm text-n-slate-11 break-words">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.STEP_2_FIELDS') }}
            </p>
            <span class="text-xs text-n-slate-11">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.FOUND_EXAMPLE') }}
            </span>
            <pre
              class="m-0 p-3 rounded-lg bg-n-alpha-2 text-xs overflow-x-auto max-w-full"
            ><code>{{ RESPONSE_FOUND_SAMPLE }}</code></pre>
            <span class="text-xs text-n-slate-11">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.NOT_FOUND_EXAMPLE') }}
            </span>
            <pre
              class="m-0 p-3 rounded-lg bg-n-alpha-2 text-xs overflow-x-auto max-w-full"
            ><code>{{ RESPONSE_NOT_FOUND_SAMPLE }}</code></pre>
          </div>

          <div class="flex flex-col gap-2 min-w-0">
            <h4 class="m-0 text-sm font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.STEP_3_TITLE') }}
            </h4>
            <details
              v-for="sample in codeSamples"
              :key="sample.key"
              class="rounded-lg border border-n-weak min-w-0"
            >
              <summary class="px-3 py-2 text-sm cursor-pointer select-none">
                {{ sample.title }}
              </summary>
              <div class="flex flex-col gap-2 px-3 pb-3 min-w-0">
                <pre
                  class="m-0 p-3 rounded-lg bg-n-alpha-2 text-xs overflow-x-auto max-w-full"
                ><code>{{ sample.code }}</code></pre>
                <Button
                  class="self-start"
                  :label="t('EXTERNAL_CONTACT_LOOKUP.GUIDE.COPY_CODE')"
                  icon="i-lucide-copy"
                  slate
                  faded
                  xs
                  @click="copyCode(sample.code)"
                />
              </div>
            </details>
          </div>

          <div class="flex flex-col gap-1">
            <h4 class="m-0 text-sm font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.STEP_4_TITLE') }}
            </h4>
            <ul class="m-0 ps-5 list-disc text-sm text-n-slate-11">
              <li v-for="tip in TIPS" :key="tip" class="break-words">
                {{ t(`EXTERNAL_CONTACT_LOOKUP.GUIDE.${tip}`) }}
              </li>
            </ul>
          </div>

          <div class="flex flex-col gap-1">
            <h4 class="m-0 text-sm font-medium">
              {{ t('EXTERNAL_CONTACT_LOOKUP.GUIDE.COMMON_ERRORS_TITLE') }}
            </h4>
            <ul class="m-0 ps-5 list-disc text-sm text-n-slate-11">
              <li v-for="item in COMMON_ERRORS" :key="item" class="break-words">
                {{ t(`EXTERNAL_CONTACT_LOOKUP.GUIDE.${item}`) }}
              </li>
            </ul>
          </div>
        </section>
      </div>
      <Dialog
        ref="regenerateDialog"
        type="alert"
        :title="t('EXTERNAL_CONTACT_LOOKUP.TOKEN.REGENERATE')"
        :description="t('EXTERNAL_CONTACT_LOOKUP.TOKEN.REGENERATE_CONFIRM')"
        :confirm-button-label="t('EXTERNAL_CONTACT_LOOKUP.TOKEN.REGENERATE')"
        :is-loading="regenerating"
        @confirm="regenerateToken"
      />
    </template>
  </SettingsLayout>
</template>
