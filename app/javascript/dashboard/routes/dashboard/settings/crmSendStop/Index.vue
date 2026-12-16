<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmSendStopAPI from 'dashboard/api/crmSendStop';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const MAX_KEYWORDS = 30;
const MAX_KEYWORD_LENGTH = 60;
const MAX_REASON_LENGTH = 255;

const { t, locale } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref(null);

// Pause
const pauseReason = ref('');
const isPausing = ref(false);
const isSavingReason = ref(false);
const pauseDialog = ref(null);
const resumeDialog = ref(null);

// Keywords
const keywords = ref([]);
const detectionEnabled = ref(true);
const newKeyword = ref('');
const keywordError = ref('');
const isSavingKeywords = ref(false);
const keywordsSaveError = ref('');

// Same idea as the server: case, accents, punctuation and spaces do not count.
const normalize = value =>
  String(value || '')
    .normalize('NFKD')
    .replace(/\p{Mn}/gu, '')
    .toLowerCase()
    .replace(/[\p{P}\p{S}]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();

const isPaused = computed(() => !!settings.value?.paused);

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

const pausedInfo = computed(() => {
  const data = settings.value;
  if (!data?.paused) return '';
  const date = formatDate(data.paused_at);
  if (data.paused_by?.name) {
    return t('CRM_SEND_STOP.PAUSE.PAUSED_BY', {
      name: data.paused_by.name,
      date,
    });
  }
  return t('CRM_SEND_STOP.PAUSE.PAUSED_AT', { date });
});

const applySettings = data => {
  settings.value = data;
  pauseReason.value = data.pause_reason || '';
  keywords.value = Array.isArray(data.opt_out_keywords)
    ? [...data.opt_out_keywords]
    : [];
  detectionEnabled.value = data.opt_out_enabled !== false;
};

const loadSettings = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await CrmSendStopAPI.getSettings();
    applySettings(data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const trimmedReason = () =>
  pauseReason.value.trim().slice(0, MAX_REASON_LENGTH);

const openPauseDialog = () => pauseDialog.value?.open();
const openResumeDialog = () => resumeDialog.value?.open();

const confirmPause = async () => {
  if (isPausing.value) return;
  isPausing.value = true;
  try {
    const { data } = await CrmSendStopAPI.pause(trimmedReason());
    applySettings(data);
    pauseDialog.value?.close();
    useAlert(t('CRM_SEND_STOP.PAUSE.PAUSED_SUCCESS'));
  } catch (_) {
    useAlert(t('CRM_SEND_STOP.PAUSE.ERROR'));
  } finally {
    isPausing.value = false;
  }
};

const confirmResume = async () => {
  if (isPausing.value) return;
  isPausing.value = true;
  try {
    const { data } = await CrmSendStopAPI.resume();
    applySettings(data);
    resumeDialog.value?.close();
    useAlert(t('CRM_SEND_STOP.PAUSE.RESUMED_SUCCESS'));
  } catch (_) {
    useAlert(t('CRM_SEND_STOP.PAUSE.ERROR'));
  } finally {
    isPausing.value = false;
  }
};

const saveReason = async () => {
  if (isSavingReason.value) return;
  isSavingReason.value = true;
  try {
    const { data } = await CrmSendStopAPI.updateSettings({
      pause_reason: trimmedReason() || null,
    });
    applySettings(data);
    useAlert(t('CRM_SEND_STOP.PAUSE.REASON_SAVED'));
  } catch (_) {
    useAlert(t('CRM_SEND_STOP.PAUSE.ERROR'));
  } finally {
    isSavingReason.value = false;
  }
};

const addKeyword = () => {
  const value = newKeyword.value.replace(/\s+/g, ' ').trim().toUpperCase();
  keywordError.value = '';
  if (!value || !normalize(value)) return;
  if (keywords.value.some(keyword => normalize(keyword) === normalize(value))) {
    keywordError.value = t('CRM_SEND_STOP.KEYWORDS.DUPLICATE');
    return;
  }
  if (keywords.value.length >= MAX_KEYWORDS) {
    keywordError.value = t('CRM_SEND_STOP.KEYWORDS.TOO_MANY', {
      count: MAX_KEYWORDS,
    });
    return;
  }
  keywords.value = [...keywords.value, value.slice(0, MAX_KEYWORD_LENGTH)];
  newKeyword.value = '';
};

const removeKeyword = keyword => {
  keywords.value = keywords.value.filter(item => item !== keyword);
};

const restoreDefaults = () => {
  keywords.value = [...(settings.value?.default_keywords || [])];
  keywordError.value = '';
};

const saveKeywords = async () => {
  if (isSavingKeywords.value) return;
  isSavingKeywords.value = true;
  keywordsSaveError.value = '';
  try {
    const { data } = await CrmSendStopAPI.updateSettings({
      opt_out_keywords: keywords.value,
      opt_out_enabled: detectionEnabled.value,
    });
    applySettings(data);
    useAlert(t('CRM_SEND_STOP.KEYWORDS.SAVED'));
  } catch (error) {
    keywordsSaveError.value =
      error?.response?.data?.message || t('CRM_SEND_STOP.KEYWORDS.SAVE_ERROR');
  } finally {
    isSavingKeywords.value = false;
  }
};

onMounted(loadSettings);
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('CRM_SEND_STOP.TITLE')"
        :description="t('CRM_SEND_STOP.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-6 pb-10 max-w-3xl">
        <div
          v-if="isLoading"
          class="flex items-center gap-2 text-n-slate-11 text-body-main"
          data-testid="send-stop-loading"
        >
          <Spinner />
          {{ t('CRM_SEND_STOP.LOADING') }}
        </div>

        <div
          v-else-if="loadFailed"
          role="alert"
          class="flex items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
        >
          <span>{{ t('CRM_SEND_STOP.LOAD_ERROR') }}</span>
          <NextButton
            data-testid="send-stop-retry"
            :label="t('CRM_SEND_STOP.RETRY')"
            slate
            faded
            sm
            @click="loadSettings"
          />
        </div>

        <template v-else>
          <section
            v-if="isPaused"
            class="flex flex-col gap-4 rounded-xl bg-n-amber-3 text-n-amber-11 p-4"
            data-testid="send-stop-paused"
            role="status"
          >
            <div class="flex items-start gap-3">
              <span class="i-lucide-octagon-pause size-6 flex-shrink-0" />
              <div class="flex flex-col gap-1">
                <h3 class="text-heading-2 mb-0">
                  {{ t('CRM_SEND_STOP.PAUSE.PAUSED_TITLE') }}
                </h3>
                <p
                  class="text-body-main mb-0"
                  data-testid="send-stop-paused-by"
                >
                  {{ pausedInfo }}
                </p>
                <p class="text-body-main mb-0">
                  {{ t('CRM_SEND_STOP.PAUSE.PAUSED_HELP') }}
                </p>
              </div>
            </div>
            <div class="flex flex-col gap-2">
              <Input
                v-model="pauseReason"
                data-testid="send-stop-reason"
                :label="t('CRM_SEND_STOP.PAUSE.REASON_LABEL')"
                :placeholder="t('CRM_SEND_STOP.PAUSE.REASON_PLACEHOLDER')"
              />
              <div>
                <NextButton
                  data-testid="send-stop-save-reason"
                  :label="t('CRM_SEND_STOP.PAUSE.REASON_SAVE')"
                  amber
                  faded
                  sm
                  :is-loading="isSavingReason"
                  :disabled="isSavingReason"
                  @click="saveReason"
                />
              </div>
            </div>
            <p class="text-body-main mb-0" data-testid="send-stop-queued">
              {{
                t('CRM_SEND_STOP.PAUSE.QUEUED', {
                  count: settings.queued_count || 0,
                })
              }}
            </p>
            <div>
              <NextButton
                data-testid="send-stop-resume"
                :label="t('CRM_SEND_STOP.PAUSE.RESUME_BUTTON')"
                icon="i-lucide-play"
                slate
                :disabled="isPausing"
                @click="openResumeDialog"
              />
            </div>
          </section>

          <section
            v-else
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            data-testid="send-stop-active"
          >
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-2 text-n-slate-12 mb-0">
                {{ t('CRM_SEND_STOP.PAUSE.TITLE') }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{ t('CRM_SEND_STOP.PAUSE.DESCRIPTION') }}
              </p>
            </div>
            <Input
              v-model="pauseReason"
              data-testid="send-stop-reason"
              :label="t('CRM_SEND_STOP.PAUSE.REASON_LABEL')"
              :placeholder="t('CRM_SEND_STOP.PAUSE.REASON_PLACEHOLDER')"
            />
            <p
              class="text-label-small text-n-slate-11 mb-0"
              data-testid="send-stop-queued"
            >
              {{
                t('CRM_SEND_STOP.PAUSE.QUEUED', {
                  count: settings.queued_count || 0,
                })
              }}
            </p>
            <div>
              <NextButton
                data-testid="send-stop-pause"
                :label="t('CRM_SEND_STOP.PAUSE.BUTTON')"
                icon="i-lucide-octagon-pause"
                amber
                lg
                class="max-w-full min-h-12 !h-auto py-2 [&>span]:whitespace-normal [&>span]:text-start"
                :disabled="isPausing"
                @click="openPauseDialog"
              />
            </div>
          </section>

          <section
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            data-testid="send-stop-keywords"
          >
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-2 text-n-slate-12 mb-0">
                {{ t('CRM_SEND_STOP.KEYWORDS.TITLE') }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{ t('CRM_SEND_STOP.KEYWORDS.DESCRIPTION') }}
              </p>
            </div>

            <div class="flex items-start justify-between gap-4">
              <div class="flex flex-col gap-1">
                <span class="text-heading-3 text-n-slate-12">
                  {{ t('CRM_SEND_STOP.KEYWORDS.ENABLED_LABEL') }}
                </span>
                <span class="text-body-main text-n-slate-11">
                  {{ t('CRM_SEND_STOP.KEYWORDS.ENABLED_HELP') }}
                </span>
              </div>
              <Switch
                v-model="detectionEnabled"
                data-testid="send-stop-detection"
                :aria-label="t('CRM_SEND_STOP.KEYWORDS.ENABLED_LABEL')"
              />
            </div>

            <div class="flex flex-col gap-2">
              <span class="text-heading-3 text-n-slate-12">
                {{ t('CRM_SEND_STOP.KEYWORDS.LIST_LABEL') }}
              </span>
              <ul
                v-if="keywords.length"
                class="flex flex-wrap gap-2 list-none m-0 p-0"
                data-testid="send-stop-keyword-list"
              >
                <li
                  v-for="keyword in keywords"
                  :key="keyword"
                  class="inline-flex items-center gap-1 rounded-lg bg-n-alpha-2 outline outline-1 -outline-offset-1 outline-n-weak ps-3 pe-1 py-1 text-label-small text-n-slate-12"
                  data-testid="send-stop-keyword"
                >
                  {{ keyword }}
                  <NextButton
                    :data-testid="`send-stop-remove-${keyword}`"
                    icon="i-lucide-x"
                    ghost
                    slate
                    xs
                    type="button"
                    :aria-label="
                      t('CRM_SEND_STOP.KEYWORDS.REMOVE', { keyword })
                    "
                    :title="t('CRM_SEND_STOP.KEYWORDS.REMOVE', { keyword })"
                    @click="removeKeyword(keyword)"
                  />
                </li>
              </ul>
              <p
                v-else
                class="text-body-main text-n-slate-11 mb-0"
                data-testid="send-stop-keywords-empty"
              >
                {{ t('CRM_SEND_STOP.KEYWORDS.EMPTY') }}
              </p>
            </div>

            <form
              class="flex items-end gap-2"
              data-testid="send-stop-add-form"
              @submit.prevent="addKeyword"
            >
              <Input
                v-model="newKeyword"
                class="flex-1"
                data-testid="send-stop-new-keyword"
                :label="t('CRM_SEND_STOP.KEYWORDS.ADD_LABEL')"
                :placeholder="t('CRM_SEND_STOP.KEYWORDS.ADD_PLACEHOLDER')"
              />
              <NextButton
                type="submit"
                data-testid="send-stop-add"
                :label="t('CRM_SEND_STOP.KEYWORDS.ADD_BUTTON')"
                slate
                faded
                :disabled="!newKeyword.trim()"
              />
            </form>
            <p
              v-if="keywordError"
              class="text-body-main text-n-ruby-11 mb-0"
              data-testid="send-stop-keyword-error"
            >
              {{ keywordError }}
            </p>

            <p
              class="text-label-small text-n-slate-11 mb-0"
              data-testid="send-stop-opted-out-count"
            >
              {{
                t('CRM_SEND_STOP.KEYWORDS.OPTED_OUT_COUNT', {
                  count: settings.opted_out_count || 0,
                })
              }}
            </p>

            <div
              v-if="keywordsSaveError"
              role="alert"
              class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
              data-testid="send-stop-keywords-error"
            >
              {{ keywordsSaveError }}
            </div>

            <div class="flex flex-wrap items-center gap-2">
              <NextButton
                data-testid="send-stop-save-keywords"
                :label="t('CRM_SEND_STOP.KEYWORDS.SAVE')"
                :is-loading="isSavingKeywords"
                :disabled="isSavingKeywords"
                @click="saveKeywords"
              />
              <NextButton
                data-testid="send-stop-restore"
                :label="t('CRM_SEND_STOP.KEYWORDS.RESTORE_DEFAULTS')"
                slate
                ghost
                @click="restoreDefaults"
              />
            </div>
          </section>
        </template>
      </div>

      <Dialog
        ref="pauseDialog"
        :title="t('CRM_SEND_STOP.PAUSE.CONFIRM_TITLE')"
        :description="t('CRM_SEND_STOP.PAUSE.CONFIRM_DESCRIPTION')"
        :confirm-button-label="t('CRM_SEND_STOP.PAUSE.CONFIRM_BUTTON')"
        :is-loading="isPausing"
        data-testid="send-stop-pause-dialog"
        @confirm="confirmPause"
      />
      <Dialog
        ref="resumeDialog"
        :title="t('CRM_SEND_STOP.PAUSE.RESUME_CONFIRM_TITLE')"
        :description="
          t('CRM_SEND_STOP.PAUSE.RESUME_CONFIRM_DESCRIPTION', {
            count: settings?.queued_count || 0,
          })
        "
        :confirm-button-label="t('CRM_SEND_STOP.PAUSE.RESUME_CONFIRM_BUTTON')"
        :is-loading="isPausing"
        data-testid="send-stop-resume-dialog"
        @confirm="confirmResume"
      />
    </template>
  </SettingsLayout>
</template>
