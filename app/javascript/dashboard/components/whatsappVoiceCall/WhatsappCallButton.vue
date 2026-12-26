<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useLocale } from 'shared/composables/useLocale';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import { useWhatsappVoiceCall } from 'dashboard/composables/useWhatsappVoiceCall';

// "Ligação de voz" of the header call menu (ConversationCallMenu), in a WhatsApp Cloud API
// inbox with outbound calls on.
// Shows the customer's call permission (Meta, with the conversation history as backup), lets the agent ask
// for it (free text inside the 24 hours, approved template with the permission button at any time) and starts
// the call when Meta allows it, also with the 24 hour window closed.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  inbox: { type: Object, default: () => ({}) },
  contact: { type: Object, default: null },
  // Messages of the conversation: the customer's answer to the request arrives here.
  messages: { type: Array, default: () => [] },
  // Pending until a person takes it (helper/pendingRule): no request is sent before that.
  mustTake: { type: Boolean, default: false },
});

const { t } = useI18n();
// Dates need `pt-BR`: the raw locale is `pt_BR`, which Intl rejects with an error that
// blanks the whole dialog.
const { resolvedLocale } = useLocale();
const { state: callState, dial } = useWhatsappVoiceCall();

const dialogRef = ref(null);
const isPanelOpen = ref(false);
const loading = ref(false);
const requesting = ref(false);
const status = ref(null);
const requestText = ref('');
// '' until the status arrives; FREE_TEXT or `name|language` of a template.
const FREE_TEXT = 'free_text';
const requestMode = ref('');
const templateValues = ref({});

const visible = computed(() => props.inbox?.whatsapp_outbound_calls === true);

const formatDate = timestamp => {
  if (!timestamp) return '';
  return new Date(timestamp * 1000).toLocaleString(resolvedLocale.value, {
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
};

const formatTime = timestamp => {
  if (!timestamp) return '';
  return new Date(timestamp * 1000).toLocaleTimeString(resolvedLocale.value, {
    hour: '2-digit',
    minute: '2-digit',
  });
};

const blockedText = computed(() => {
  const reason = status.value?.blocked_reason;
  return reason ? t(`WHATSAPP_VOICE_CALL.OUTBOUND.BLOCKED.${reason}`) : '';
});

const permissionStatus = computed(() => status.value?.permission?.status);

const hasPermission = computed(() =>
  ['permanent', 'temporary'].includes(permissionStatus.value)
);

// Permission first (Meta, or the conversation history when Meta did not answer), then the last request.
const permissionText = computed(() => {
  const data = status.value;
  if (!data || data.blocked_reason) return '';
  const request = data.request;
  if (permissionStatus.value === 'permanent') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.PERMANENT');
  }
  if (permissionStatus.value === 'temporary') {
    return data.permission.expires_at
      ? t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.TEMPORARY', {
          date: formatDate(data.permission.expires_at),
        })
      : t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.TEMPORARY_NO_DATE');
  }
  if (request?.state === 'pending') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUESTED', {
      date: formatDate(request.requested_at),
    });
  }
  if (request?.state === 'rejected') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REJECTED', {
      date: formatDate(request.responded_at),
    });
  }
  if (request?.state === 'failed') {
    return request.error
      ? t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUEST_FAILED_REASON', {
          reason: request.error,
        })
      : t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUEST_FAILED');
  }
  return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.NONE');
});

// Where the answer came from: Meta (with the time it was read) or the history.
const sourceText = computed(() => {
  const permission = status.value?.permission;
  if (!permission || status.value?.blocked_reason) return '';
  if (permission.source === 'history') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.SOURCE_HISTORY');
  }
  if (permission.source === 'meta' && permission.checked_at) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.SOURCE_META', {
      time: formatTime(permission.checked_at),
    });
  }
  return '';
});

// The history says the customer allowed calls, Meta says the permission is gone.
const historyText = computed(() => {
  const history = status.value?.history_permission;
  if (!history || hasPermission.value) return '';
  if (history.status === 'permanent') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.HISTORY_PERMANENT');
  }
  return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.HISTORY_TEMPORARY', {
    date: formatDate(history.expires_at),
  });
});

const permissionTone = computed(() => {
  if (hasPermission.value) return 'text-n-teal-11';
  if (status.value?.request?.state === 'rejected') return 'text-n-ruby-11';
  return 'text-n-slate-12';
});

const windowOpen = computed(() => status.value?.messaging_window_open === true);
const templates = computed(() => status.value?.templates || []);
const templateKey = template => `${template.name}|${template.language}`;
const selectedTemplate = computed(
  () =>
    templates.value.find(
      template => templateKey(template) === requestMode.value
    ) || null
);
const usesTemplate = computed(() => !!selectedTemplate.value);

const showRequest = computed(
  () =>
    !!status.value &&
    !status.value.blocked_reason &&
    permissionStatus.value !== 'permanent'
);

// Outside the 24 hours only a template with the permission button can ask.
const needsTemplate = computed(() => !windowOpen.value);
const missingTemplate = computed(
  () => needsTemplate.value && templates.value.length === 0
);

// Requests sent in the last 24 hours and 7 days, from Meta (or our history).
const requestLimits = computed(() => {
  const limits = status.value?.request_limits || [];
  const day = limits.find(limit => limit.period === 'day');
  const week = limits.find(limit => limit.period === 'week');
  return { day, week };
});

const limitsText = computed(() => {
  const { day, week } = requestLimits.value;
  if (!day && !week) return '';
  return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LIMITS', {
    day: day?.used ?? 0,
    dayMax: day?.max ?? 1,
    week: week?.used ?? 0,
    weekMax: week?.max ?? 2,
  });
});

const limitReached = computed(
  () =>
    !!status.value &&
    !status.value.can_request_permission &&
    !status.value.meta_error
);

const nextRequestText = computed(() => {
  if (!limitReached.value) return '';
  const { day, week } = requestLimits.value;
  const resets = [day, week]
    .filter(limit => limit && limit.used >= limit.max && limit.resets_at)
    .map(limit => limit.resets_at);
  if (!resets.length)
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LIMIT_REACHED');
  return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LIMIT_REACHED_UNTIL', {
    date: formatDate(Math.max(...resets)),
  });
});

const variablesFilled = computed(() =>
  (selectedTemplate.value?.variables || []).every(key =>
    (templateValues.value[key] || '').trim()
  )
);

const canRequest = computed(
  () =>
    showRequest.value &&
    !props.mustTake &&
    status.value.can_request_permission &&
    (usesTemplate.value
      ? variablesFilled.value
      : windowOpen.value && !!requestText.value.trim())
);

const requestHint = computed(() => {
  if (!showRequest.value) return '';
  if (props.mustTake)
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.MUST_TAKE');
  if (hasPermission.value) return '';
  if (nextRequestText.value) return nextRequestText.value;
  if (needsTemplate.value && !missingTemplate.value) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.WINDOW_CLOSED_TEMPLATE');
  }
  return '';
});

const templatePreview = computed(() => {
  const template = selectedTemplate.value;
  if (!template) return '';
  return template.body.replace(/\{\{\s*(\w+)\s*\}\}/g, (match, key) => {
    const value = (templateValues.value[key] || '').trim();
    return value || match;
  });
});

const canCall = computed(
  () =>
    !!status.value &&
    !status.value.blocked_reason &&
    status.value.can_start_call &&
    !status.value.live_call &&
    !callState.active
);

const callHint = computed(() => {
  const data = status.value;
  if (!data || data.blocked_reason) return '';
  if (data.live_call || callState.active) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS');
  }
  if (hasPermission.value && !data.can_start_call && !data.meta_error) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.CALL_LIMIT');
  }
  return '';
});

// The agent has to know before calling: Meta announces it to both sides when the call starts.
const captureText = computed(() => {
  const { record, transcribe } = status.value?.capture || {};
  if (record && transcribe)
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.CAPTURE.BOTH');
  if (record) return t('WHATSAPP_VOICE_CALL.OUTBOUND.CAPTURE.RECORD');
  if (transcribe) return t('WHATSAPP_VOICE_CALL.OUTBOUND.CAPTURE.TRANSCRIBE');
  return '';
});

// Free text inside the 24 hours; outside, the first approved template.
const pickDefaultMode = () => {
  if (selectedTemplate.value) return;
  if (windowOpen.value) {
    requestMode.value = FREE_TEXT;
    return;
  }
  requestMode.value = templates.value.length
    ? templateKey(templates.value[0])
    : '';
};

let lastLoad = 0;

// A silent load keeps what is on screen while it runs, and when it fails.
const loadStatus = async ({ silent = false } = {}) => {
  lastLoad += 1;
  const load = lastLoad;
  if (!silent) loading.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.outboundStatus(
      props.conversationId
    );
    if (load === lastLoad) {
      status.value = data;
      pickDefaultMode();
    }
  } catch (error) {
    if (load !== lastLoad || (silent && status.value)) return;
    if (error?.response?.status === 403) {
      status.value = { blocked_reason: 'not_inbox_member' };
    } else {
      status.value = null;
      useAlert(t('WHATSAPP_VOICE_CALL.OUTBOUND.LOAD_ERROR'));
    }
  } finally {
    if (load === lastLoad) loading.value = false;
  }
};

// Changes when the customer answers a permission request, or when the request fails.
const permissionAnswers = computed(() =>
  props.messages
    .filter(message => {
      const data = message.content_attributes?.whatsapp_call_permission;
      if (!data) return false;
      return (
        data.type === 'reply' ||
        data.state !== 'pending' ||
        message.status === 'failed'
      );
    })
    .map(message => message.id)
    .join()
);

watch(permissionAnswers, () => {
  if (isPanelOpen.value) loadStatus({ silent: true });
});

watch(requestMode, () => {
  templateValues.value = {};
});

const openPanel = () => {
  isPanelOpen.value = true;
  status.value = null;
  requestMode.value = '';
  templateValues.value = {};
  requestText.value = t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.DEFAULT_TEXT');
  dialogRef.value?.open();
  loadStatus();
};

// Reasons our server gives (they have their own text); anything else is Meta's text.
const BLOCKED_REASONS = [
  'not_whatsapp_cloud',
  'disabled',
  'not_inbox_member',
  'contact_blocked',
  'contact_blacklisted',
  'no_identifier',
  'account_paused',
  'outside_hours',
  'call_in_progress',
  'outside_messaging_window',
  'sip_active',
  'template_not_found',
  'template_variables_missing',
];

const requestErrorText = error => {
  const { error: reason, reason: refusal } = error?.response?.data || {};
  if (refusal === 'pending') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.MUST_TAKE');
  }
  if (BLOCKED_REASONS.includes(reason)) {
    return t(`WHATSAPP_VOICE_CALL.OUTBOUND.BLOCKED.${reason}`);
  }
  return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.ERROR');
};

const requestPermission = async () => {
  if (!canRequest.value || requesting.value) return;
  requesting.value = true;
  try {
    const template = selectedTemplate.value;
    const request = template
      ? WhatsappVoiceCallsAPI.requestPermission(props.conversationId, '', {
          template: { name: template.name, language: template.language },
          variables: templateValues.value,
        })
      : WhatsappVoiceCallsAPI.requestPermission(
          props.conversationId,
          requestText.value.trim()
        );
    const { data } = await request;
    status.value = data.status;
    pickDefaultMode();
    useAlert(t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.SENT'));
  } catch (error) {
    useAlert(requestErrorText(error));
  } finally {
    requesting.value = false;
  }
};

const startCall = () => {
  if (!canCall.value) return;
  dialogRef.value?.close();
  dial({
    conversationId: props.conversationId,
    contact: props.contact,
    inboxName: props.inbox?.name || '',
  });
};

const closePanel = () => dialogRef.value?.close();

const busy = computed(() => !!callState.active);

defineExpose({ visible, busy, open: openPanel });
</script>

<template>
  <Dialog
    v-if="visible"
    ref="dialogRef"
    :title="t('WHATSAPP_VOICE_CALL.OUTBOUND.TITLE')"
    :confirm-button-label="t('WHATSAPP_VOICE_CALL.OUTBOUND.CALL_NOW')"
    :disable-confirm-button="!canCall"
    width="md"
    overflow-y-auto
    @close="isPanelOpen = false"
    @confirm="startCall"
  >
    <div class="flex flex-col gap-4 text-sm min-w-0">
      <p v-if="loading" class="text-n-slate-11">
        {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.LOADING') }}
      </p>
      <template v-else-if="status">
        <p
          v-if="blockedText"
          class="text-n-amber-11"
          data-test-id="whatsapp-call-blocked"
        >
          {{ blockedText }}
        </p>
        <template v-else>
          <div class="flex flex-col gap-1">
            <p
              :class="permissionTone"
              class="font-medium break-words"
              data-test-id="whatsapp-call-permission"
            >
              {{ permissionText }}
            </p>
            <p
              v-if="sourceText"
              class="text-xs text-n-slate-11"
              data-test-id="whatsapp-call-permission-source"
            >
              {{ sourceText }}
            </p>
          </div>
          <p
            v-if="historyText"
            class="text-xs text-n-amber-11 break-words"
            data-test-id="whatsapp-call-history"
          >
            {{ historyText }}
          </p>
          <p
            v-if="status.meta_error"
            class="text-n-ruby-11 break-words"
            data-test-id="whatsapp-call-meta-error"
          >
            {{
              t('WHATSAPP_VOICE_CALL.OUTBOUND.META_ERROR', {
                message: status.meta_error,
              })
            }}
          </p>
          <p v-if="callHint" class="text-n-amber-11">{{ callHint }}</p>
          <p
            v-if="captureText"
            class="text-xs text-n-slate-12 rounded-lg bg-n-alpha-2 px-2.5 py-2 break-words"
            data-test-id="whatsapp-call-capture"
          >
            {{ captureText }}
          </p>

          <div
            v-if="showRequest"
            class="flex flex-col gap-2 min-w-0"
            data-test-id="whatsapp-call-request-section"
          >
            <div
              v-if="missingTemplate"
              class="flex flex-col gap-2 rounded-lg bg-n-alpha-2 px-3 py-2.5 text-xs text-n-slate-12"
              data-test-id="whatsapp-call-no-template"
            >
              <p class="text-sm font-medium">
                {{
                  t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.NO_TEMPLATE_TITLE')
                }}
              </p>
              <p class="text-xs break-words">
                {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.NO_TEMPLATE_TEXT') }}
              </p>
              <router-link
                v-if="status.can_manage_templates"
                :to="{
                  name: 'settings_templates_new',
                  query: { inbox_id: inbox.id, call_permission: 1 },
                }"
                class="text-xs font-medium text-n-blue-11 hover:underline"
                data-test-id="whatsapp-call-templates-link"
                @click="closePanel"
              >
                {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.OPEN_TEMPLATES') }}
              </router-link>
              <p v-else class="text-xs text-n-slate-11">
                {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.ASK_ADMIN') }}
              </p>
            </div>
            <template v-else>
              <label
                v-if="templates.length"
                for="whatsapp-call-request-mode"
                class="text-xs font-medium text-n-slate-11"
              >
                {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.MODE_LABEL') }}
              </label>
              <select
                v-if="templates.length"
                id="whatsapp-call-request-mode"
                v-model="requestMode"
                class="!mb-0 text-sm w-full min-w-0"
                data-test-id="whatsapp-call-request-mode"
              >
                <option v-if="windowOpen" :value="FREE_TEXT">
                  {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.FREE_TEXT') }}
                </option>
                <option
                  v-for="template in templates"
                  :key="templateKey(template)"
                  :value="templateKey(template)"
                >
                  {{
                    t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.TEMPLATE_OPTION', {
                      name: template.name,
                      language: template.language,
                    })
                  }}
                </option>
              </select>

              <template v-if="usesTemplate">
                <p
                  class="text-xs text-n-slate-12 rounded-lg bg-n-alpha-2 px-2.5 py-2 whitespace-pre-line break-words"
                  data-test-id="whatsapp-call-template-preview"
                >
                  {{ templatePreview }}
                </p>
                <div
                  v-for="key in selectedTemplate.variables"
                  :key="key"
                  class="flex flex-col gap-1"
                >
                  <label
                    :for="`whatsapp-call-variable-${key}`"
                    class="text-xs font-medium text-n-slate-11"
                  >
                    {{
                      t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.VARIABLE', {
                        key,
                      })
                    }}
                  </label>
                  <input
                    :id="`whatsapp-call-variable-${key}`"
                    v-model="templateValues[key]"
                    type="text"
                    maxlength="200"
                    class="!mb-0 text-sm"
                    :data-test-id="`whatsapp-call-variable-${key}`"
                  />
                </div>
              </template>
              <template v-else>
                <label
                  for="whatsapp-call-request-text"
                  class="text-xs font-medium text-n-slate-11"
                >
                  {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LABEL') }}
                </label>
                <textarea
                  id="whatsapp-call-request-text"
                  v-model="requestText"
                  rows="3"
                  maxlength="1024"
                  class="!mb-0 text-sm"
                  :disabled="!windowOpen || !status.can_request_permission"
                />
              </template>
            </template>
            <p
              v-if="requestHint"
              class="text-xs text-n-slate-11 break-words"
              data-test-id="whatsapp-call-request-hint"
            >
              {{ requestHint }}
            </p>
            <p
              v-if="limitsText"
              class="text-xs text-n-slate-11 break-words"
              data-test-id="whatsapp-call-request-limits"
            >
              {{ limitsText }}
            </p>
            <NextButton
              v-if="!missingTemplate"
              type="button"
              icon="i-ph-paper-plane-tilt"
              :label="
                usesTemplate
                  ? t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.BUTTON_TEMPLATE')
                  : t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.BUTTON')
              "
              color="blue"
              size="sm"
              variant="faded"
              :disabled="!canRequest"
              :is-loading="requesting"
              data-test-id="whatsapp-call-request"
              @click="requestPermission"
            />
          </div>
        </template>
        <p class="text-xs text-n-slate-11">
          {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.RULES') }}
        </p>
      </template>
    </div>
  </Dialog>
</template>
