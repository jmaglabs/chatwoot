<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { EVENT_TYPE_GROUPS } from 'dashboard/helper/auditlogHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import AiTeamEvaluateSetup from '../crm/aiTeam/components/AiTeamEvaluateSetup.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import {
  ACTIVITY_STATUSES,
  AGENT_KINDS,
  CHAT_HOSTS,
  agentNameKey,
  keyOf,
} from '../crm/aiTeam/helpers';
import ActivityTimeline from './components/ActivityTimeline.vue';
import AiTeamActivityList from './components/AiTeamActivityList.vue';
import FilterSelect from './components/FilterSelect.vue';
import RatingsList from './components/RatingsList.vue';
import { ACTIVITY_LOG_ROUTES } from './activityLog.routes';
import {
  AI_TEAM,
  CHANNEL_CHOICES,
  PERIODS,
  RATINGS,
  SCORE_CHOICES,
  SETTINGS,
  TYPES,
  changedQuery,
  hasFilters,
  periodOf,
  ratingsParams,
  scoreOf,
  timelineParams,
  typeOf,
  whoOf,
} from './filters';

// Análise > Registro de atividades: one list with everything people and the
// AI did. Análise > Avaliações: the ratings the AI gave, the same page at an
// address of its own (also in O que mostrar), with the setup of who rates on
// top. Equipe de IA, the requests and proposals of the team, is another: there
// the proposals are approved, and who is not an administrator opens only it,
// with what they asked. The filters stay in the address, so a link opens the
// same view.
const MIN_SEARCH = 3;
const OWN_ROUTES = {
  [RATINGS]: ACTIVITY_LOG_ROUTES.RATINGS,
  [AI_TEAM]: ACTIVITY_LOG_ROUTES.AI_TEAM,
};

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute, isCloudFeatureEnabled } = useAccount();
const { isAdmin } = useAdmin();

const setFilters = changes => {
  router.replace({ query: changedQuery(route.query, changes) });
};

const isRatings = computed(() => route.name === ACTIVITY_LOG_ROUTES.RATINGS);
const isTeam = computed(() => route.name === ACTIVITY_LOG_ROUTES.AI_TEAM);
const type = computed(() => {
  if (isRatings.value) return RATINGS;
  return isTeam.value ? AI_TEAM : typeOf(route.query);
});
const isSettings = computed(() => type.value === SETTINGS);
const setType = tipo => {
  const { tipo: next, ...query } = changedQuery(route.query, { tipo });
  if (OWN_ROUTES[next]) {
    router.push(accountScopedRoute(OWN_ROUTES[next], {}, query));
  } else if (isRatings.value || isTeam.value) {
    router.push(
      accountScopedRoute(
        ACTIVITY_LOG_ROUTES.LOG,
        {},
        next ? { ...query, tipo: next } : query
      )
    );
  } else {
    setFilters({ tipo });
  }
};
const who = computed(() => whoOf(route.query));
const period = computed(() => periodOf(route.query));

// Literal keys, so the i18n checks see every text.
const typeOptions = computed(() => {
  const texts = {
    atendimento: t('ACTIVITY_LOG.TYPE.SERVICE'),
    ligacoes: t('ACTIVITY_LOG.TYPE.CALLS'),
    avaliacoes: t('ACTIVITY_LOG.TYPE.RATINGS'),
    vendas: t('ACTIVITY_LOG.TYPE.SALES'),
    ia: t('ACTIVITY_LOG.TYPE.AI_WORK'),
    equipe: t('ACTIVITY_LOG.TYPE.AI_TEAM'),
    redes: t('ACTIVITY_LOG.TYPE.SOCIAL'),
    configuracoes: t('ACTIVITY_LOG.TYPE.SETTINGS'),
    exclusoes: t('ACTIVITY_LOG.TYPE.DELETIONS'),
  };
  const keys = Object.keys(TYPES).filter(
    key => !OWN_ROUTES[key] || isCloudFeatureEnabled(FEATURE_FLAGS.AI_AGENTS)
  );
  return [
    { value: '', label: t('ACTIVITY_LOG.TYPE.ALL') },
    ...keys.map(value => ({ value, label: texts[value] })),
  ];
});

const authors = ref({ people: [], agents: [] });
const whoOptions = computed(() => [
  { value: '', label: t('ACTIVITY_LOG.WHO.ALL') },
  { value: 'pessoas', label: t('ACTIVITY_LOG.WHO.PEOPLE') },
  { value: 'ia', label: t('ACTIVITY_LOG.WHO.AI') },
  ...(isRatings.value
    ? []
    : [{ value: 'automacoes', label: t('ACTIVITY_LOG.WHO.AUTOMATION') }]),
]);
const choices = (list, prefix) =>
  list.map(({ id, name }) => ({ value: `${prefix}-${id}`, label: name }));
const whoGroups = computed(() => [
  {
    label: t('ACTIVITY_LOG.WHO.GROUP_PEOPLE'),
    options: choices(authors.value.people, 'pessoa'),
  },
  {
    label: t('ACTIVITY_LOG.WHO.GROUP_AGENTS'),
    options: choices(authors.value.agents, 'agente'),
  },
]);

const periodOptions = computed(() => {
  const texts = {
    hoje: t('ACTIVITY_LOG.PERIOD.TODAY'),
    7: t('ACTIVITY_LOG.PERIOD.WEEK'),
    30: t('ACTIVITY_LOG.PERIOD.MONTH'),
    90: t('ACTIVITY_LOG.PERIOD.QUARTER'),
    datas: t('ACTIVITY_LOG.PERIOD.CUSTOM'),
  };
  return PERIODS.map(value => ({ value, label: texts[value] }));
});
const isCustom = computed(() => period.value.key === 'datas');
// "Escolher datas" starts from the period that was on the screen.
const setPeriod = value =>
  setFilters({
    periodo: value,
    ...(value === 'datas' && {
      de: period.value.since,
      ate: period.value.until,
    }),
  });

// The filters of the Equipe de IA.
const agent = computed(() =>
  keyOf(route.query.agente, [...AGENT_KINDS, 'assistant'])
    ? route.query.agente
    : ''
);
const status = computed(() =>
  keyOf(route.query.situacao, ACTIVITY_STATUSES) ? route.query.situacao : ''
);
const agentOptions = computed(() => [
  { value: '', label: t('CRM_AI_TEAM.ACTIVITY.ALL_AGENTS') },
  // The Treinador shows with the Curador (the filter brings both).
  ...[...AGENT_KINDS, 'assistant']
    .filter(kind => !CHAT_HOSTS[kind])
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    .map(kind => ({ value: kind, label: t(agentNameKey(kind)) })),
]);
const statusOptions = computed(() => [
  { value: '', label: t('CRM_AI_TEAM.ACTIVITY.ALL_STATUSES') },
  ...ACTIVITY_STATUSES.map(value => ({
    value,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_AI_TEAM.ACTIVITY.STATUSES.${value.toUpperCase()}`),
  })),
]);

const channelOptions = computed(() => {
  const texts = {
    conversas: t('ACTIVITY_LOG.RATINGS.CHANNEL.CONVERSATION'),
    ligacoes: t('ACTIVITY_LOG.RATINGS.CHANNEL.CALL'),
  };
  return [
    { value: '', label: t('ACTIVITY_LOG.RATINGS.CHANNEL.ALL') },
    ...CHANNEL_CHOICES.map(value => ({ value, label: texts[value] })),
  ];
});
const scoreOptions = computed(() => {
  const texts = {
    com: t('ACTIVITY_LOG.RATINGS.SCORE.RATED'),
    baixa: t('ACTIVITY_LOG.RATINGS.SCORE.LOW'),
    sem: t('ACTIVITY_LOG.RATINGS.SCORE.UNRATED'),
    todas: t('ACTIVITY_LOG.RATINGS.SCORE.ALL'),
  };
  return SCORE_CHOICES.map(value => ({ value, label: texts[value] }));
});

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const eventGroups = computed(() =>
  EVENT_TYPE_GROUPS.map(({ key, types }) => ({
    label: t(`AUDIT_LOGS.FILTERS.EVENT_TYPE_GROUPS.${key}`),
    options: types.map(item => ({
      value: item.value,
      label: t(`AUDIT_LOGS.FILTERS.EVENT_TYPES.${item.key}`),
    })),
  }))
);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
const eventOptions = computed(() => [
  { value: '', label: t('AUDIT_LOGS.FILTERS.ALL_EVENTS') },
]);

// What is typed goes to the address after a pause; an address opened from
// elsewhere fills the field.
const search = ref(route.query.busca || '');
let pushedSearch = search.value;
const pushSearch = useDebounceFn(() => {
  const text = search.value.trim();
  const busca = text.length >= MIN_SEARCH ? text : '';
  if (!isSettings.value || busca === (route.query.busca || '')) return;
  pushedSearch = busca;
  setFilters({ busca });
}, 500);
watch(
  () => route.query.busca || '',
  busca => {
    if (busca === pushedSearch) return;
    pushedSearch = busca;
    search.value = busca;
  }
);

const clearFilters = () => {
  search.value = '';
  pushedSearch = '';
  router.replace({
    query: type.value && !OWN_ROUTES[type.value] ? { tipo: type.value } : {},
  });
};
// The list of the team has no period and no "Quem fez".
const canClear = computed(() =>
  isTeam.value ? Boolean(agent.value || status.value) : hasFilters(route.query)
);
const description = computed(() => {
  if (isRatings.value) return t('ACTIVITY_LOG.RATINGS.DESCRIPTION');
  return isTeam.value
    ? t('CRM_AI_TEAM.ACTIVITY.DESCRIPTION')
    : t('ACTIVITY_LOG.DESCRIPTION');
});
</script>

<template>
  <CrmPageLayout
    :title="
      isRatings ? t('ACTIVITY_LOG.RATINGS.TITLE') : t('ACTIVITY_LOG.TITLE')
    "
    :description="description"
  >
    <AiTeamEvaluateSetup
      v-if="isRatings && isCloudFeatureEnabled(FEATURE_FLAGS.AI_AGENTS)"
    />
    <div class="flex flex-col min-w-0 gap-2">
      <div class="flex flex-col min-w-0 gap-2 sm:flex-row sm:flex-wrap">
        <FilterSelect
          v-if="isAdmin"
          :model-value="type"
          :label="t('ACTIVITY_LOG.TYPE.LABEL')"
          :options="typeOptions"
          data-testid="filter-type"
          @update:model-value="setType"
        />
        <template v-if="isTeam">
          <FilterSelect
            :model-value="agent"
            :label="t('CRM_AI_TEAM.ACTIVITY.FILTER_AGENT')"
            :options="agentOptions"
            data-testid="filter-agent"
            @update:model-value="agente => setFilters({ agente })"
          />
          <FilterSelect
            :model-value="status"
            :label="t('CRM_AI_TEAM.ACTIVITY.FILTER_STATUS')"
            :options="statusOptions"
            data-testid="filter-status"
            @update:model-value="situacao => setFilters({ situacao })"
          />
        </template>
        <FilterSelect
          v-if="!isTeam"
          :model-value="who"
          :label="
            isRatings
              ? t('ACTIVITY_LOG.WHO.LABEL_RATINGS')
              : t('ACTIVITY_LOG.WHO.LABEL')
          "
          :options="whoOptions"
          :groups="whoGroups"
          data-testid="filter-who"
          @update:model-value="quem => setFilters({ quem })"
        />
        <FilterSelect
          v-if="!isTeam"
          :model-value="period.key"
          :label="t('ACTIVITY_LOG.PERIOD.LABEL')"
          :options="periodOptions"
          data-testid="filter-period"
          @update:model-value="setPeriod"
        />
        <template v-if="isRatings">
          <FilterSelect
            :model-value="route.query.canal || ''"
            :label="t('ACTIVITY_LOG.RATINGS.CHANNEL.LABEL')"
            :options="channelOptions"
            data-testid="filter-channel"
            @update:model-value="canal => setFilters({ canal })"
          />
          <FilterSelect
            :model-value="scoreOf(route.query)"
            :label="t('ACTIVITY_LOG.RATINGS.SCORE.LABEL')"
            :options="scoreOptions"
            data-testid="filter-score"
            @update:model-value="nota => setFilters({ nota })"
          />
        </template>
        <template v-if="isSettings">
          <FilterSelect
            :model-value="route.query.evento || ''"
            :label="t('ACTIVITY_LOG.EVENT.LABEL')"
            :options="eventOptions"
            :groups="eventGroups"
            data-testid="filter-event"
            @update:model-value="evento => setFilters({ evento })"
          />
          <input
            v-model="search"
            type="search"
            :placeholder="t('ACTIVITY_LOG.SEARCH')"
            :aria-label="t('ACTIVITY_LOG.SEARCH')"
            class="w-full sm:!w-60 !h-9 sm:!h-8 !py-0 !mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12"
            data-testid="filter-search"
            @input="pushSearch"
          />
        </template>
        <Button
          v-if="canClear"
          :label="t('ACTIVITY_LOG.CLEAR')"
          icon="i-lucide-x"
          variant="ghost"
          color="slate"
          size="sm"
          type="button"
          class="self-start"
          data-testid="filter-clear"
          @click="clearFilters"
        />
      </div>
      <div v-if="isCustom && !isTeam" class="flex min-w-0 gap-2 sm:max-w-sm">
        <label
          class="flex flex-col flex-1 min-w-0 gap-1 mb-0 text-xs text-n-slate-11"
        >
          {{ t('ACTIVITY_LOG.PERIOD.FROM') }}
          <input
            type="date"
            :value="period.since"
            class="w-full !h-9 !py-0 !mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12"
            data-testid="filter-from"
            @change="setFilters({ de: $event.target.value })"
          />
        </label>
        <label
          class="flex flex-col flex-1 min-w-0 gap-1 mb-0 text-xs text-n-slate-11"
        >
          {{ t('ACTIVITY_LOG.PERIOD.TO') }}
          <input
            type="date"
            :value="period.until"
            class="w-full !h-9 !py-0 !mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12"
            data-testid="filter-until"
            @change="setFilters({ ate: $event.target.value })"
          />
        </label>
      </div>
    </div>

    <AiTeamActivityList v-if="isTeam" :agent-kind="agent" :status="status" />
    <p
      v-else-if="period.invalid"
      role="alert"
      class="m-0 text-sm text-n-ruby-11"
      data-testid="period-invalid"
    >
      {{ t('ACTIVITY_LOG.PERIOD.INVALID') }}
    </p>
    <RatingsList
      v-else-if="isRatings"
      :params="ratingsParams(route.query)"
      @page="pagina => setFilters({ pagina })"
      @authors="list => (authors = list)"
    />
    <ActivityTimeline
      v-else
      :params="timelineParams(route.query)"
      :filtered="Boolean(type) || hasFilters(route.query)"
      @authors="list => (authors = list)"
    />
  </CrmPageLayout>
</template>
