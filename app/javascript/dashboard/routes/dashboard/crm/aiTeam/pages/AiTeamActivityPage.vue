<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { AiTeamActivitiesAPI } from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AiTeamTabs from '../components/AiTeamTabs.vue';
import {
  ACTIVITY_KINDS,
  ACTIVITY_STATUSES,
  AGENT_KINDS,
  agentNameKey,
  apiError,
  keyOf,
  leadDetails,
  leadNote,
} from '../helpers';

// Registro de atividades: everything the Equipe de IA answered, did or
// proposed, newest first. Administrators see the whole account; the others
// what they asked (the API filters it). A proposal waiting for a person (e.g.
// the companies the Prospector found) is approved or rejected here too.
const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const ALL = '';
const agentKind = ref(ALL);
const status = ref(ALL);
const rows = ref([]);
const nextPage = ref(null);
const isLoading = ref(true);
const isLoadingMore = ref(false);
const hasError = ref(false);
// The row being approved or rejected, and the rows whose list is open.
const deciding = ref(null);
const openLists = ref({});

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const agentName = kind => (agentNameKey(kind) ? t(agentNameKey(kind)) : kind);
const kindLabel = kind => {
  const key = keyOf(kind, ACTIVITY_KINDS);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return key ? t(`CRM_AI_TEAM.ACTIVITY.KINDS.${key}`) : kind;
};
const statusLabel = value => {
  const key = keyOf(value, ACTIVITY_STATUSES);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return key ? t(`CRM_AI_TEAM.ACTIVITY.STATUSES.${key}`) : value;
};
const STATUS_COLORS = {
  done: 'bg-n-teal-3 text-n-teal-11',
  approved: 'bg-n-teal-3 text-n-teal-11',
  proposed: 'bg-n-blue-3 text-n-blue-11',
  rejected: 'bg-n-alpha-2 text-n-slate-11',
  failed: 'bg-n-ruby-3 text-n-ruby-11',
  blocked: 'bg-n-amber-3 text-n-amber-11',
};

const agentOptions = computed(() => [
  { value: ALL, label: t('CRM_AI_TEAM.ACTIVITY.ALL') },
  ...[...AGENT_KINDS, 'assistant'].map(kind => ({
    value: kind,
    label: agentName(kind),
  })),
]);
const statusOptions = computed(() => [
  { value: ALL, label: t('CRM_AI_TEAM.ACTIVITY.ALL') },
  ...ACTIVITY_STATUSES.map(value => ({
    value,
    label: statusLabel(value),
  })),
]);

const when = seconds =>
  new Date(seconds * 1000).toLocaleString(locale.value.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'short',
  });

const conversationRoute = row =>
  row.conversation_display_id
    ? accountScopedRoute('inbox_conversation', {
        conversation_id: row.conversation_display_id,
      })
    : null;

const leadsOf = row => row.proposal?.leads || [];
// The agent may name its approve button ("Enviar boas_vindas para 12 leads").
const approveLabel = row =>
  row.proposal?.approve_label ||
  t(
    'CRM_AI_TEAM.ACTIVITY.CREATE',
    { count: leadsOf(row).length },
    leadsOf(row).length
  );
const canDecide = row => row.status === 'proposed' && leadsOf(row).length > 0;
const toggleList = row => {
  openLists.value = { ...openLists.value, [row.id]: !openLists.value[row.id] };
};

const decide = async (row, approve) => {
  deciding.value = row.id;
  try {
    const { data } = approve
      ? await AiTeamActivitiesAPI.approve(row.id)
      : await AiTeamActivitiesAPI.reject(row.id);
    rows.value = rows.value.map(item => (item.id === row.id ? data : item));
    const created = data.result?.created ?? 0;
    const notice = data.result?.notice;
    useAlert(
      approve
        ? notice ||
            t(
              'CRM_AI_TEAM.DECISION.APPROVED_ALERT',
              { count: created },
              created
            )
        : t('CRM_AI_TEAM.DECISION.REJECTED_ALERT')
    );
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.DECISION.ERROR')));
  } finally {
    deciding.value = null;
  }
};

// Only the latest request may change the screen.
let lastRequest = 0;
const load = async (page = 1) => {
  lastRequest += 1;
  const request = lastRequest;
  if (page === 1) isLoading.value = true;
  else isLoadingMore.value = true;
  hasError.value = false;
  try {
    const { data } = await AiTeamActivitiesAPI.list({
      page,
      agent_kind: agentKind.value || undefined,
      status: status.value || undefined,
    });
    if (request !== lastRequest) return;
    const payload = data.payload || [];
    rows.value = page === 1 ? payload : [...rows.value, ...payload];
    nextPage.value = data.next_page || null;
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) {
      isLoading.value = false;
      isLoadingMore.value = false;
    }
  }
};

watch([agentKind, status], () => load(1));
onMounted(() => load(1));
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_TEAM.ACTIVITY.TITLE')"
    :description="t('CRM_AI_TEAM.ACTIVITY.DESCRIPTION')"
  >
    <template #tabs>
      <AiTeamTabs />
    </template>
    <div class="flex flex-wrap items-end gap-3">
      <label class="flex flex-col gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_TEAM.ACTIVITY.FILTER_AGENT') }}
        <Select v-model="agentKind" :options="agentOptions" />
      </label>
      <label class="flex flex-col gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_TEAM.ACTIVITY.FILTER_STATUS') }}
        <Select v-model="status" :options="statusOptions" />
      </label>
    </div>
    <div v-if="isLoading" class="flex justify-center py-10"><Spinner /></div>
    <div v-else-if="hasError" class="flex flex-col items-start gap-2">
      <p class="m-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_TEAM.LOAD_ERROR') }}
      </p>
      <Button
        size="sm"
        variant="faded"
        color="slate"
        :label="t('CRM_AI_TEAM.RETRY')"
        @click="load(1)"
      />
    </div>
    <p v-else-if="!rows.length" class="m-0 text-sm text-n-slate-11">
      {{ t('CRM_AI_TEAM.ACTIVITY.EMPTY') }}
    </p>
    <template v-else>
      <ul class="flex flex-col gap-2 p-0 m-0 list-none">
        <li
          v-for="row in rows"
          :key="row.id"
          class="flex flex-col min-w-0 gap-1.5 p-3 rounded-lg outline outline-1 outline-n-weak bg-n-solid-1"
          data-testid="ai-team-activity"
        >
          <div class="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs">
            <span class="font-medium text-n-slate-12">
              {{ agentName(row.agent_kind) }}
            </span>
            <span class="text-n-slate-11">· {{ kindLabel(row.kind) }}</span>
            <span
              class="px-1.5 py-0.5 rounded"
              :class="STATUS_COLORS[row.status] || 'bg-n-alpha-2'"
            >
              {{ statusLabel(row.status) }}
            </span>
            <span class="text-n-slate-11 ms-auto">{{
              when(row.created_at)
            }}</span>
          </div>
          <p class="m-0 text-sm break-words text-n-slate-12">
            {{ row.summary }}
          </p>
          <p
            v-if="row.kind === 'settings' && row.instructions"
            class="p-2 m-0 text-xs whitespace-pre-wrap break-words rounded bg-n-alpha-1 text-n-slate-12"
            data-testid="ai-team-activity-instructions"
          >
            {{ row.instructions }}
          </p>
          <p
            v-if="row.result?.notice"
            class="m-0 text-xs text-n-slate-11"
            data-testid="ai-team-activity-notice"
          >
            {{ row.result.notice }}
          </p>
          <p
            v-else-if="row.result?.created !== undefined"
            class="m-0 text-xs text-n-slate-11"
            data-testid="ai-team-activity-created"
          >
            {{
              t(
                'CRM_AI_TEAM.ACTIVITY.CREATED',
                { count: row.result.created },
                row.result.created
              )
            }}
          </p>
          <div
            v-if="leadsOf(row).length"
            class="flex flex-wrap items-center gap-2"
          >
            <template v-if="canDecide(row)">
              <Button
                size="sm"
                icon="i-lucide-check"
                :is-loading="deciding === row.id"
                :disabled="deciding !== null"
                class="!h-auto min-h-8 max-w-full py-1.5"
                data-testid="ai-team-activity-approve"
                @click="decide(row, true)"
              >
                <!-- The label may name a long template: wrap it, never cut it. -->
                <span
                  class="min-w-0 text-start break-words [overflow-wrap:anywhere]"
                >
                  {{ approveLabel(row) }}
                </span>
              </Button>
              <Button
                size="sm"
                variant="faded"
                color="slate"
                icon="i-lucide-x"
                :label="t('CRM_AI_TEAM.ACTIVITY.REJECT')"
                :disabled="deciding !== null"
                data-testid="ai-team-activity-reject"
                @click="decide(row, false)"
              />
            </template>
            <Button
              size="sm"
              variant="link"
              color="blue"
              :label="
                openLists[row.id]
                  ? t('CRM_AI_TEAM.ACTIVITY.HIDE_LIST')
                  : t('CRM_AI_TEAM.ACTIVITY.SHOW_LIST', {
                      count: leadsOf(row).length,
                    })
              "
              :aria-expanded="Boolean(openLists[row.id])"
              data-testid="ai-team-activity-list"
              @click="toggleList(row)"
            />
          </div>
          <ul
            v-if="openLists[row.id]"
            class="flex flex-col min-w-0 p-0 m-0 list-none rounded-lg outline outline-1 outline-n-weak divide-y divide-n-weak"
          >
            <li
              v-for="(lead, index) in leadsOf(row)"
              :key="`${lead.phone || lead.name}-${index}`"
              class="flex flex-col min-w-0 px-3 py-2 text-sm"
            >
              <span class="font-medium break-words text-n-slate-12">
                {{ lead.name }}
              </span>
              <span
                v-if="leadNote(lead)"
                class="text-xs break-words text-n-slate-12 [overflow-wrap:anywhere]"
              >
                {{ leadNote(lead) }}
              </span>
              <span
                v-if="leadDetails(lead)"
                class="text-xs break-words text-n-slate-11 [overflow-wrap:anywhere]"
              >
                {{ leadDetails(lead) }}
              </span>
            </li>
          </ul>
          <div
            class="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-n-slate-11"
          >
            <span v-if="row.user">
              {{ t('CRM_AI_TEAM.ACTIVITY.BY', { name: row.user.name }) }}
            </span>
            <span v-if="row.decided_by">
              {{
                t('CRM_AI_TEAM.ACTIVITY.DECIDED_BY', {
                  name: row.decided_by.name,
                })
              }}
            </span>
            <RouterLink
              v-if="conversationRoute(row)"
              :to="conversationRoute(row)"
              class="text-n-blue-11 hover:underline"
            >
              {{ t('CRM_AI_TEAM.ACTIVITY.OPEN_CONVERSATION') }}
              #{{ row.conversation_display_id }}
            </RouterLink>
          </div>
        </li>
      </ul>
      <Button
        v-if="nextPage"
        size="sm"
        variant="faded"
        color="slate"
        class="self-center"
        :label="t('CRM_AI_TEAM.ACTIVITY.LOAD_MORE')"
        :is-loading="isLoadingMore"
        @click="load(nextPage)"
      />
    </template>
  </CrmPageLayout>
</template>
