<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import ButtonV4 from 'next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Conexão e segurança › Verificar webhook (WhatsApp Cloud). Opens with what
// this server saw (last event and last refusal); "Testar agora" also asks
// Meta, read only, without sending any message, at most once every 30 s per
// inbox (the server answers 429 with retry_after sooner).
const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
});

const PREFIX = 'INBOX_MGMT.WEBHOOK_CHECK';

const STATES = {
  working: {
    key: 'WORKING',
    icon: 'i-lucide-check-circle',
    color: 'text-n-teal-11',
  },
  no_recent_events: {
    key: 'NO_RECENT_EVENTS',
    icon: 'i-lucide-clock',
    color: 'text-n-amber-11',
  },
  error: {
    key: 'ERROR',
    icon: 'i-lucide-alert-triangle',
    color: 'text-n-ruby-11',
  },
};

const CHECK_ICONS = {
  ok: { icon: 'i-lucide-check-circle', color: 'text-n-teal-11' },
  warning: { icon: 'i-lucide-alert-triangle', color: 'text-n-amber-11' },
  error: { icon: 'i-lucide-circle-x', color: 'text-n-ruby-11' },
  unknown: { icon: 'i-lucide-circle-help', color: 'text-n-slate-10' },
};

const { t, te } = useI18n();
const { resolvedLocale } = useLocale();

const result = ref(null);
const isLoading = ref(true);
const isTesting = ref(false);
const loadError = ref('');
const waitSeconds = ref(0);
const LIVE_INTERVAL = 30;
let waitTimer = null;

const stopWait = () => {
  if (waitTimer) clearInterval(waitTimer);
  waitTimer = null;
};

const startWait = seconds => {
  stopWait();
  waitSeconds.value = Math.max(1, Math.ceil(Number(seconds) || LIVE_INTERVAL));
  waitTimer = setInterval(() => {
    waitSeconds.value -= 1;
    if (waitSeconds.value <= 0) {
      waitSeconds.value = 0;
      stopWait();
    }
  }, 1000);
};

const fetchCheck = async (live = false) => {
  try {
    const { data } = await InboxHealthAPI.getWebhookCheck(props.inboxId, {
      live,
    });
    result.value = data;
    loadError.value = '';
    if (live) startWait(LIVE_INTERVAL);
  } catch (error) {
    if (live && error?.response?.status === 429) {
      startWait(error.response.data?.retry_after);
      loadError.value = '';
      return;
    }
    loadError.value = t(live ? `${PREFIX}.TEST_ERROR` : `${PREFIX}.LOAD_ERROR`);
  }
};

const testNow = async () => {
  if (waitSeconds.value > 0) return;
  isTesting.value = true;
  await fetchCheck(true);
  isTesting.value = false;
};

const testLabel = computed(() => {
  if (isTesting.value) return t(`${PREFIX}.TESTING`);
  if (waitSeconds.value > 0) {
    return t(`${PREFIX}.WAIT`, { seconds: waitSeconds.value });
  }
  return t(`${PREFIX}.TEST_NOW`);
});

onMounted(async () => {
  await fetchCheck(false);
  isLoading.value = false;
});

onBeforeUnmount(stopWait);

const formatDateTime = value => {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return value;
  return new Intl.DateTimeFormat(resolvedLocale.value, {
    dateStyle: 'short',
    timeStyle: 'short',
  }).format(date);
};

const state = computed(() => STATES[result.value?.state] || null);

const failureReason = failure => {
  const detailKey = `${PREFIX}.FAILURE_DETAILS.${failure.detail}`;
  if (failure.detail && te(detailKey)) return t(detailKey);
  const key = `${PREFIX}.FAILURE_REASONS.${failure.reason}`;
  return te(key) ? t(key) : failure.reason;
};

// current: nothing accepted after the refusal; interleaved: refusals keep
// coming between accepted events (another Meta app calls this address with
// another secret); resolved: an accepted event came after it (no problem now).
// Older servers send no status: treat it as current.
const failureStatus = computed(() => {
  const failure = result.value?.last_failure;
  if (!failure) return null;
  return ['current', 'interleaved', 'resolved'].includes(failure.status)
    ? failure.status
    : 'current';
});

const failureResolved = computed(() => failureStatus.value === 'resolved');

const hasChecks = computed(() => Boolean(result.value?.checks?.length));
const failedCheck = computed(() =>
  result.value?.checks?.find(check => check.status === 'error')
);

// What to do now, in one sentence.
const tip = computed(() => {
  const current = result.value;
  if (!current) return '';
  if (current.state !== 'error') {
    if (failureStatus.value === 'interleaved') {
      return t(`${PREFIX}.LAST_FAILURE.INTERLEAVED`);
    }
    return t(`${PREFIX}.TIPS.${STATES[current.state]?.key || 'WORKING'}`);
  }
  if (failedCheck.value) return t(`${PREFIX}.TIPS.FIX_BELOW`);
  const { reason, detail } = current.last_failure || {};
  const detailKey = `${PREFIX}.FAILURE_TIPS.${detail}`;
  if (detail && te(detailKey)) return t(detailKey);
  const key = `${PREFIX}.FAILURE_TIPS.${reason}`;
  return te(key) ? t(key) : t(`${PREFIX}.TIPS.ERROR`);
});

const appLabel = app => {
  if (!app?.id) return app?.name || '';
  return app.name ? `${app.name} (ID ${app.id})` : `ID ${app.id}`;
};

// The Meta app this test used and where its App ID came from.
const testedApp = computed(() => {
  const app = result.value?.app;
  if (!app?.id) return '';
  const sourceKey = `${PREFIX}.APP_SOURCES.${app.source}`;
  const label = appLabel(app);
  return t(`${PREFIX}.APP`, {
    app: te(sourceKey) ? `${label}, ${t(sourceKey)}` : label,
  });
});

const LEVELS = ['phone_number', 'whatsapp_business_account', 'application'];

const appNames = apps =>
  (apps || [])
    .map(app => (typeof app === 'string' ? app : app.name || app.id))
    .filter(Boolean)
    .join(', ');

const checkText = check => {
  const base = `${PREFIX}.CHECKS.${check.key}`;
  const reasonKey = `${base}.${check.reason || check.status}`;
  const values = {
    url: check.url || '',
    apps: appNames(check.apps),
    app: appLabel({ id: check.app_id, name: check.app_name }),
    missing: (check.missing || []).join(', '),
    level: LEVELS.includes(check.level)
      ? t(`${PREFIX}.LEVELS.${check.level}`)
      : '',
  };
  if (check.reason === 'meta_error') {
    return check.message
      ? t(`${PREFIX}.META_ERROR_WITH_MESSAGE`, { message: check.message })
      : t(`${PREFIX}.META_ERROR`);
  }
  if (!te(reasonKey)) return t(`${PREFIX}.META_ERROR`);
  const text = t(reasonKey, values);
  if (check.owner?.id) {
    return `${text} ${t(`${base}.OWNER`, { owner: appLabel(check.owner) })}`;
  }
  return text;
};

const MARKERS = `${PREFIX}.CHECKS.waba_subscription.MARKERS`;

// Apps subscribed to the WhatsApp account, with which one is this inbox's and
// where each one sends the events (when Meta tells).
const subscribedApps = check =>
  (check.key === 'waba_subscription' && Array.isArray(check.apps)
    ? check.apps.filter(app => typeof app === 'object')
    : []
  ).map(app => {
    const markers = [];
    if (app.saved) markers.push(t(`${MARKERS}.saved`));
    if (app.points_here === true) markers.push(t(`${MARKERS}.points_here`));
    else if (app.points_here === false) {
      markers.push(t(`${MARKERS}.points_elsewhere`));
    } else markers.push(t(`${MARKERS}.points_unknown`));
    return {
      key: app.id || app.name,
      label: appLabel(app),
      markers: markers.join(' · '),
      here: app.points_here === true,
      saved: Boolean(app.saved),
    };
  });

const checks = computed(() =>
  (result.value?.checks || []).map(check => ({
    ...check,
    label: t(`${PREFIX}.CHECKS.${check.key}.LABEL`),
    text: checkText(check),
    subscribedApps: subscribedApps(check),
    ...(CHECK_ICONS[check.status] || CHECK_ICONS.unknown),
  }))
);

const copyCallbackUrl = async () => {
  await copyTextToClipboard(result.value.callback_url);
  useAlert(t(`${PREFIX}.COPIED`));
};
</script>

<template>
  <div
    class="flex flex-col gap-5 p-5 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-2 min-w-0"
    data-testid="whatsapp-webhook-check"
  >
    <div class="flex flex-col gap-4 justify-between items-start sm:flex-row">
      <div class="flex flex-col gap-1 min-w-0">
        <h3 class="text-heading-2 text-n-slate-12 break-words">
          {{ t(`${PREFIX}.TITLE`) }}
        </h3>
        <p class="text-body-main text-n-slate-11 mb-0 break-words">
          {{ t(`${PREFIX}.DESCRIPTION`) }}
        </p>
      </div>
      <ButtonV4
        sm
        solid
        blue
        icon="i-lucide-refresh-cw"
        class="flex-shrink-0"
        data-testid="webhook-check-test-now"
        :is-loading="isTesting"
        :disabled="isLoading || isTesting || waitSeconds > 0"
        :label="testLabel"
        @click="testNow"
      />
    </div>

    <p
      v-if="waitSeconds > 0 && !result?.checked_at"
      class="p-3 mb-0 rounded-lg bg-n-amber-2 text-label-small text-n-amber-11 break-words"
      data-testid="webhook-check-wait"
      role="status"
    >
      {{ t(`${PREFIX}.TOO_MANY`, { seconds: waitSeconds }) }}
    </p>

    <p
      v-if="loadError"
      class="p-3 mb-0 rounded-lg bg-n-ruby-2 text-label-small text-n-ruby-11 break-words"
      role="alert"
    >
      {{ loadError }}
    </p>

    <p v-if="isLoading" class="mb-0 text-body-main text-n-slate-11">
      {{ t(`${PREFIX}.LOADING`) }}
    </p>

    <template v-else-if="result">
      <div
        class="flex flex-col gap-2 p-4 rounded-lg border border-n-weak bg-n-solid-1"
        data-testid="webhook-check-state"
      >
        <span
          v-if="state"
          class="inline-flex gap-1.5 items-center self-start px-2 py-0.5 min-h-6 text-label rounded-md bg-n-alpha-2"
          :class="state.color"
        >
          <Icon :icon="state.icon" class="flex-shrink-0 w-4 h-4" />
          {{ t(`${PREFIX}.STATES.${state.key}`) }}
        </span>
        <p class="mb-0 text-body-main text-n-slate-12 break-words">
          {{ tip }}
        </p>
        <p
          v-if="result.checked_at"
          class="mb-0 text-label-small text-n-slate-10"
        >
          {{
            t(`${PREFIX}.CHECKED_AT`, {
              time: formatDateTime(result.checked_at),
            })
          }}
        </p>
        <p
          v-if="testedApp"
          class="mb-0 text-label-small text-n-slate-11 break-words"
          data-testid="webhook-check-app"
        >
          {{ testedApp }}
        </p>
        <p v-else class="mb-0 text-label-small text-n-slate-10">
          {{ t(`${PREFIX}.TEST_NOTE`) }}
        </p>
      </div>

      <div class="grid grid-cols-1 gap-4 xs:grid-cols-2">
        <div
          class="flex flex-col gap-1 p-4 rounded-lg border border-n-weak bg-n-solid-1 min-w-0"
          data-testid="webhook-check-last-event"
        >
          <span class="text-body-main font-medium text-n-slate-11">
            {{ t(`${PREFIX}.LAST_EVENT.LABEL`) }}
          </span>
          <template v-if="result.last_event">
            <span class="text-label text-n-slate-12">
              {{ formatDateTime(result.last_event.at) }}
            </span>
            <span class="text-label-small text-n-teal-11 break-words">
              {{
                result.last_event.signed
                  ? t(`${PREFIX}.LAST_EVENT.OK`, {
                      field: result.last_event.field,
                    })
                  : t(`${PREFIX}.LAST_EVENT.UNSIGNED`, {
                      field: result.last_event.field,
                    })
              }}
            </span>
          </template>
          <span v-else class="text-label text-n-slate-12 break-words">
            {{ t(`${PREFIX}.LAST_EVENT.NONE`) }}
          </span>
        </div>
        <div
          class="flex flex-col gap-1 p-4 rounded-lg border border-n-weak bg-n-solid-1 min-w-0"
          data-testid="webhook-check-last-failure"
        >
          <span class="text-body-main font-medium text-n-slate-11">
            {{ t(`${PREFIX}.LAST_FAILURE.LABEL`) }}
          </span>
          <template v-if="result.last_failure">
            <span class="text-label text-n-slate-12">
              {{ formatDateTime(result.last_failure.at) }}
            </span>
            <span
              class="text-label-small break-words"
              :class="failureResolved ? 'text-n-slate-11' : 'text-n-ruby-11'"
              data-testid="webhook-check-failure-reason"
              :data-status="failureStatus"
            >
              {{ failureReason(result.last_failure) }}
            </span>
            <span
              v-if="failureResolved"
              class="text-label-small text-n-slate-11 break-words"
              data-testid="webhook-check-failure-note"
            >
              {{ t(`${PREFIX}.LAST_FAILURE.RESOLVED`) }}
            </span>
            <span
              v-else-if="failureStatus === 'interleaved'"
              class="text-label-small text-n-ruby-11 break-words"
              data-testid="webhook-check-failure-note"
            >
              {{ t(`${PREFIX}.LAST_FAILURE.INTERLEAVED`) }}
            </span>
            <span
              v-if="result.last_failure.recent_count > 0"
              class="text-label-small text-n-slate-11 break-words"
              data-testid="webhook-check-failure-recent"
            >
              {{
                t(`${PREFIX}.LAST_FAILURE.RECENT_COUNT`, {
                  count: result.last_failure.recent_count,
                })
              }}
            </span>
            <span
              v-if="
                failureStatus === 'current' && result.last_failure.count > 1
              "
              class="text-label-small text-n-slate-11 break-words"
              data-testid="webhook-check-failure-count"
            >
              {{
                t(`${PREFIX}.LAST_FAILURE.COUNT`, {
                  count: result.last_failure.count,
                })
              }}
            </span>
          </template>
          <span v-else class="text-label text-n-slate-12 break-words">
            {{ t(`${PREFIX}.LAST_FAILURE.NONE`) }}
          </span>
        </div>
      </div>

      <div
        v-if="result.callback_url"
        class="flex flex-col gap-1 p-4 rounded-lg border border-n-weak bg-n-solid-1 min-w-0"
      >
        <span class="text-body-main font-medium text-n-slate-11">
          {{ t(`${PREFIX}.CALLBACK_URL`) }}
        </span>
        <div class="flex gap-2 items-center min-w-0">
          <span
            class="flex-1 min-w-0 font-mono text-label-small break-all text-n-slate-12"
          >
            {{ result.callback_url }}
          </span>
          <ButtonV4
            v-tooltip.top="t(`${PREFIX}.COPY`)"
            type="button"
            ghost
            sm
            slate
            icon="i-lucide-copy"
            class="flex-shrink-0"
            :aria-label="t(`${PREFIX}.COPY`)"
            @click="copyCallbackUrl"
          />
        </div>
      </div>

      <ul
        v-if="hasChecks"
        class="flex flex-col gap-2 p-0 m-0 list-none"
        data-testid="webhook-check-list"
      >
        <li
          v-for="check in checks"
          :key="check.key"
          class="flex gap-3 items-start p-4 rounded-lg border border-n-weak bg-n-solid-1 min-w-0"
          :data-status="check.status"
        >
          <Icon
            :icon="check.icon"
            class="flex-shrink-0 mt-0.5 w-4 h-4"
            :class="check.color"
          />
          <div class="flex flex-col gap-1 min-w-0">
            <span class="text-body-main font-medium text-n-slate-12">
              {{ check.label }}
            </span>
            <span class="text-label-small text-n-slate-11 break-words">
              {{ check.text }}
            </span>
            <ul
              v-if="check.subscribedApps.length"
              class="flex flex-col gap-1 p-0 mt-1 mb-0 list-none"
              data-testid="webhook-check-apps"
            >
              <li
                v-for="app in check.subscribedApps"
                :key="app.key"
                class="flex flex-wrap gap-x-2 items-baseline min-w-0 text-label-small"
                :data-here="app.here"
              >
                <span
                  class="font-medium break-words min-w-0"
                  :class="app.here ? 'text-n-teal-11' : 'text-n-slate-12'"
                >
                  {{ app.label }}
                </span>
                <span class="text-n-slate-10 break-words min-w-0">
                  {{ app.markers }}
                </span>
              </li>
            </ul>
          </div>
        </li>
      </ul>
    </template>
  </div>
</template>
